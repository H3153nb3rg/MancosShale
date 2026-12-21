// ---------------- Streifen-Renderer für Papercut und Linien ----------------
// Das Bild wird in waagrechten Streifen berechnet. Jeder Streifen bekommt oben und unten
// einen Überlapp für Schattenversatz, Weichzeichnung und Kantenlicht. So bleibt der
// Speicherbedarf klein, egal ob Vorschau oder A2 @ 360 dpi.

interface RowSink {
  // rgb: gepackte 0xRRGGBB-Werte, rows Zeilen ab Bildzeile y0, Breite w
  void put(int y0, int rows, int w, int[] rgb);
}

PImage renderPreview(int w, int hh) {
  final PImage img = createImage(w, hh, RGB);
  img.loadPixels();
  renderBands(w, hh, new RowSink() {
    public void put(int y0, int rows, int w, int[] rgb) {
      for (int i = 0; i < rows * w; i++) img.pixels[y0 * w + i] = 0xFF000000 | rgb[i];
    }
  }, false);
  img.updatePixels();
  return img;
}

void renderBands(int W, int H, RowSink sink, boolean verbose) {
  ensureMaps();
  if (pMode.i() == 0) { renderRelief(W, H, sink, verbose); return; }
  if (pMode.i() == 1) ensureLines();
  if (pMode.i() == 2 || pGround.i() == 1) ensureContours();
  renderLayers(W, H, sink, verbose);
}

void renderLayers(int W, int H, RowSink sink, boolean verbose) {
  float s = W / sheetW;                  // px pro mm

  float la = radians(pLight.v);
  float lx = cos(la), ly = -sin(la);     // Richtung zum Licht (Bildschirm, y nach unten)
  int sdx = round(-lx * pShLen.v * s), sdy = round(-ly * pShLen.v * s);
  int blurR = round(pShSoft.v * s * 0.5);
  float ew = max(1, EDGE_MM * s);
  int ox = round(lx * ew), oy = round(ly * ew);
  if (ox == 0 && oy == 0) ox = 1;
  float st = pPcSh.v, ed = pEdge.v;

  int margin = abs(sdy) + 3 * blurR + abs(oy) + 2;
  int band = min(BAND_ROWS, H);
  int maxRows = min(H, band + 2 * margin);
  int cap = W * maxRows;

  float[] R = new float[cap], G = new float[cap], B = new float[cap];
  float[] m = new float[cap], sh = new float[cap], tmp = new float[cap];
  int[] out = new int[W * band];
  PGraphics pg = createGraphics(W, maxRows);
  pg.smooth(8);

  boolean lineMode = pMode.i() == 1;
  boolean onPaper = lineMode && pGround.i() == 0;
  ArrayList<Loop> sheet = new ArrayList<Loop>();
  sheet.add(rectLoop());
  int L = onPaper ? 1 : layers.size();

  long t0 = millis();
  for (int y0 = 0; y0 < H; y0 += band) {
    int rows = min(band, H - y0);
    int a0 = max(0, y0 - margin), a1 = min(H, y0 + rows + margin);
    int ah = a1 - a0, n = W * ah;
    Arrays.fill(R, 0, n, 20); Arrays.fill(G, 0, n, 20); Arrays.fill(B, 0, n, 22);

    for (int k = 0; k < L; k++) {
      drawMask(pg, onPaper ? sheet : layers.get(k), s, a0, a1, m, n);

      // Schatten dieser Lage auf alles darunter
      if (k > 0 && st > 0) {
        shiftArr(m, sh, sdx, sdy, W, ah);
        if (blurR > 0) boxBlur3(sh, tmp, W, ah, blurR);
        for (int i = 0; i < n; i++) {
          float f = 1 - st * sh[i];
          R[i] *= f; G[i] *= f; B[i] *= f;
        }
      }

      // Lage selbst mit Kantenlicht (zum Licht) und Kantenschatten (vom Licht weg)
      int c = onPaper ? PAPER : layerCols[k];
      float cr = (c >> 16) & 0xFF, cg = (c >> 8) & 0xFF, cb = c & 0xFF;
      for (int y = 0; y < ah; y++) {
        int ya = constrain(y + oy, 0, ah - 1) * W;
        int yb = constrain(y - oy, 0, ah - 1) * W;
        for (int x = 0; x < W; x++) {
          int i = y * W + x;
          float a = m[i];
          if (a <= 0) continue;
          float toward = m[ya + constrain(x + ox, 0, W - 1)];
          float away   = m[yb + constrain(x - ox, 0, W - 1)];
          float f = 1 + ed * (0.9 * (1 - toward) - 0.6 * (1 - away));
          R[i] = R[i] * (1 - a) + cr * f * a;
          G[i] = G[i] * (1 - a) + cg * f * a;
          B[i] = B[i] * (1 - a) + cb * f * a;
        }
      }
    }

    if (lineMode) {
      int ink = PALS[pPal.i()][0];
      drawStrokes(pg, s, a0, a1, m, n);
      float ir = (ink >> 16) & 0xFF, ig = (ink >> 8) & 0xFF, ib = ink & 0xFF;
      for (int i = 0; i < n; i++) {
        float a = m[i];
        R[i] += (ir - R[i]) * a; G[i] += (ig - G[i]) * a; B[i] += (ib - B[i]) * a;
      }
    }

    int off = (y0 - a0) * W;
    for (int i = 0; i < rows * W; i++) {
      int j = off + i;
      int r = constrain(round(R[j]), 0, 255), g2 = constrain(round(G[j]), 0, 255), b = constrain(round(B[j]), 0, 255);
      out[i] = (r << 16) | (g2 << 8) | b;
    }
    sink.put(y0, rows, W, out);
    if (verbose) println("  Zeilen " + (y0 + rows) + " / " + H + "  (" + (millis() - t0) / 1000 + " s)");
  }
}

// Lage als Graustufen-Maske für die Bildzeilen [a0, a1): Tiefe gerade = Fläche, ungerade = Loch
void drawMask(PGraphics pg, ArrayList<Loop> loops, float s, int a0, int a1, float[] m, int n) {
  pg.beginDraw();
  pg.resetMatrix();
  pg.background(0);
  pg.noStroke();
  pg.translate(0, -a0);
  for (Loop l : loops) {
    if (l.by1 * s < a0 - 1 || l.by0 * s > a1 + 1) continue;
    pg.fill(l.depth % 2 == 0 ? 255 : 0);
    pg.beginShape();
    for (int i = 0; i < l.x.length; i++) pg.vertex(l.x[i] * s, l.y[i] * s);
    pg.endShape(CLOSE);
  }
  pg.endDraw();
  pg.loadPixels();
  for (int i = 0; i < n; i++) m[i] = (pg.pixels[i] & 0xFF) / 255.0;
}

void shiftArr(float[] src, float[] dst, int ox, int oy, int w, int hh) {
  for (int y = 0; y < hh; y++) {
    int sy = constrain(y - oy, 0, hh - 1) * w;
    for (int x = 0; x < w; x++) dst[y * w + x] = src[sy + constrain(x - ox, 0, w - 1)];
  }
}

void drawStrokes(PGraphics pg, float s, int a0, int a1, float[] m, int n) {
  pg.beginDraw();
  pg.resetMatrix();
  pg.background(0);
  pg.noStroke();
  pg.fill(255);
  pg.translate(0, -a0);
  for (Stroke q : strokes) {
    if (q.by1 * s < a0 - 1 || q.by0 * s > a1 + 1) continue;
    float[][] o = q.outline();
    pg.beginShape();
    for (int i = 0; i < o[0].length; i++) pg.vertex(o[0][i] * s, o[1][i] * s);
    pg.endShape(CLOSE);
  }
  pg.endDraw();
  pg.loadPixels();
  for (int i = 0; i < n; i++) m[i] = (pg.pixels[i] & 0xFF) / 255.0;
}
