// ---------------- Linien: Falllinien (Rillen) und Talkerben als Vektoren ----------------
// Jede Linie folgt dem Gefälle. Abstand und Breite hängen am Tonwert: Schatten dicht und
// kräftig, Licht offen und fein. Linien sind gefüllte Bänder, damit sie an- und abschwellen.

ArrayList<Stroke> strokes = new ArrayList<Stroke>();
boolean linesDirty = true;

class Stroke {
  float[] x, y, w;       // Mittellinie und Breite in mm
  float by0, by1;
  boolean valley;
  Stroke(float[] x, float[] y, float[] w, boolean valley) {
    this.x = x; this.y = y; this.w = w; this.valley = valley;
    by0 = Float.MAX_VALUE; by1 = -Float.MAX_VALUE;
    for (int i = 0; i < y.length; i++) { by0 = min(by0, y[i] - w[i]); by1 = max(by1, y[i] + w[i]); }
  }
  // Umriss des Bands: hin auf der einen, zurück auf der anderen Seite
  float[][] outline() {
    int n = x.length;
    float[] ox = new float[2 * n], oy = new float[2 * n];
    for (int i = 0; i < n; i++) {
      int a = max(0, i - 1), b = min(n - 1, i + 1);
      float dx = x[b] - x[a], dy = y[b] - y[a], l = max(0.000001, sqrt(dx * dx + dy * dy));
      float nx = -dy / l * w[i] * 0.5, ny = dx / l * w[i] * 0.5;
      ox[i] = x[i] + nx; oy[i] = y[i] + ny;
      ox[2 * n - 1 - i] = x[i] - nx; oy[2 * n - 1 - i] = y[i] - ny;
    }
    return new float[][] { ox, oy };
  }
}

// Belegungsraster für den Linienabstand
float ocS;
int ocW, ocH, ptN;
int[] ocHead, ptNext, ptLine;
float[] ptX, ptY;

void addPoint(float x, float y, int line) {
  if (ptN == ptX.length) {
    ptX = Arrays.copyOf(ptX, ptN * 2); ptY = Arrays.copyOf(ptY, ptN * 2);
    ptNext = Arrays.copyOf(ptNext, ptN * 2); ptLine = Arrays.copyOf(ptLine, ptN * 2);
  }
  int c = constrain((int) (y / ocS), 0, ocH - 1) * ocW + constrain((int) (x / ocS), 0, ocW - 1);
  ptX[ptN] = x; ptY[ptN] = y; ptLine[ptN] = line; ptNext[ptN] = ocHead[c];
  ocHead[c] = ptN++;
}

boolean tooClose(float x, float y, float d) {
  int cx = (int) (x / ocS), cy = (int) (y / ocS), r = ceil(d / ocS);
  float d2 = d * d;
  for (int j = max(0, cy - r); j <= min(ocH - 1, cy + r); j++) {
    for (int i = max(0, cx - r); i <= min(ocW - 1, cx + r); i++) {
      for (int p = ocHead[j * ocW + i]; p >= 0; p = ptNext[p]) {
        float dx = ptX[p] - x, dy = ptY[p] - y;
        if (dx * dx + dy * dy < d2) return true;
      }
    }
  }
  return false;
}

float[] flowH, flowTone;

void ensureLines() {
  if (linesDirty) {
    long t = millis();
    buildLines();
    lineMs = millis() - t;
    linesDirty = false;
    renderDirty = true;
  }
}

float lineGap(float tone) { return pLineD.v * (0.62 + 2.6 * tone * tone); }

void buildLines() {
  strokes = new ArrayList<Stroke>();
  final float mm = longCells() / max(sheetW, sheetH);      // Zellen je mm
  float u = max(sheetW, sheetH) / 594.0;
  float fr = pFrame.v + 0.3;
  float[] tmp = new float[gw * gh];
  flowH = h.clone();
  boxBlur3(flowH, tmp, gw, gh, max(1, round(longCells() * 0.0010)));
  flowTone = toneMap.clone();
  boxBlur3(flowTone, tmp, gw, gh, max(1, round(longCells() * 0.0016)));

  ocS = max(0.2, pLineD.v);
  ocW = ceil(sheetW / ocS) + 1; ocH = ceil(sheetH / ocS) + 1;
  ocHead = new int[ocW * ocH];
  Arrays.fill(ocHead, -1);
  ptX = new float[1 << 16]; ptY = new float[1 << 16]; ptNext = new int[1 << 16]; ptLine = new int[1 << 16];
  ptN = 0;

  if (pValley.v > 0) buildValleys(mm, u, fr);

  // Startpunkte zufällig verstreut; dunkle Zonen zuerst, damit dort die Linien durchlaufen
  int seed = pSeed.i() + 501;
  int cand = round(sheetW * sheetH / sq(pLineD.v) * 1.1);
  float step = max(0.15, min(0.7 * u, pLineD.v * 0.5));
  float minLen = pLineD.v * 4;
  FloatList fx = new FloatList(), fy = new FloatList(), bx = new FloatList(), by = new FloatList();
  for (int pass = 0; pass < 4; pass++) {
    for (int c = 0; c < cand; c++) {
      float x = fr + hash01(c, pass, seed) * (sheetW - 2 * fr), y = fr + hash01(c, pass, seed + 1) * (sheetH - 2 * fr);
      float tn = bilin(flowTone, x * mm, y * mm);
      if (tn > (pass + 1) * 0.3 || tn > pLineT.v) continue;
      if (tooClose(x, y, lineGap(tn))) continue;
      fx.clear(); fy.clear(); bx.clear(); by.clear();
      trace(x, y, -1, step, mm, fr, fx, fy);
      trace(x, y, 1, step, mm, fr, bx, by);
      int n = fx.size() + bx.size() + 1;
      if (n * step < minLen) continue;
      float[] lxs = new float[n], lys = new float[n], lw = new float[n];
      int o = 0;
      for (int i = bx.size() - 1; i >= 0; i--) { lxs[o] = bx.get(i); lys[o++] = by.get(i); }
      lxs[o] = x; lys[o++] = y;
      for (int i = 0; i < fx.size(); i++) { lxs[o] = fx.get(i); lys[o++] = fy.get(i); }
      for (int i = 0; i < n; i++) {
        float t = bilin(flowTone, lxs[i] * mm, lys[i] * mm);
        float k = pow(1 - t, 1.5);
        float taper = min(1, min(i + 0.4, n - 0.6 - i) * step / (pLineD.v * 3.5));
        lw[i] = max(0.02, pLineW.v * (0.12 + 0.98 * k) * taper);
        addPoint(lxs[i], lys[i], strokes.size());
      }
      strokes.add(new Stroke(lxs, lys, lw, false));
    }
  }
}

// dir -1: bergab, +1: bergauf
void trace(float x, float y, int dir, float step, float mm, float fr, FloatList ox, FloatList oy) {
  float px = 0, py = 0;
  for (int s = 0; s < 900; s++) {
    float cx = x * mm, cy = y * mm, e = 1.0;
    float gx = bilin(flowH, cx + e, cy) - bilin(flowH, cx - e, cy);
    float gy = bilin(flowH, cx, cy + e) - bilin(flowH, cx, cy - e);
    float l = sqrt(gx * gx + gy * gy);
    if (l * longCells() * 0.5 < 0.02) return;                         // Ebene
    gx *= dir / l; gy *= dir / l;
    if (s > 0) {
      if (gx * px + gy * py < 0.2) return;                            // Kamm oder Kerbe erreicht
      gx = 0.6 * gx + 0.4 * px; gy = 0.6 * gy + 0.4 * py;
      l = sqrt(gx * gx + gy * gy); gx /= l; gy /= l;
    }
    x += gx * step; y += gy * step;
    if (x < fr || y < fr || x > sheetW - fr || y > sheetH - fr) return;
    float t = bilin(flowTone, x * mm, y * mm);
    if (t > pLineT.v + 0.06 || tooClose(x, y, lineGap(t) * 0.55)) return;
    ox.append(x); oy.append(y);
    px = gx; py = gy;
  }
}

// Talkerben: Abflussnetz ab einem Mindesteinzugsgebiet, Breite wächst mit dem Wasser
void buildValleys(float mm, float u, float fr) {
  if (level != levelG.length - 1) return;
  int n = sx * sy;
  float thr = sq(pValT.v * 0.01);
  boolean[] fed = new boolean[n], done = new boolean[n];
  for (int k = 0; k < n; k++) if (acc[k] > thr && !isBase[k]) fed[recv[k]] = true;
  for (int o = 0; o < n; o++) {
    int k = order[o];
    if (acc[k] <= thr || fed[k] || isBase[k]) continue;
    FloatList xs = new FloatList(), ys = new FloatList(), ws = new FloatList();
    while (true) {
      float x = (k % sx - marginCells) / mm, y = (k / sx - marginCells) / mm;
      if (x >= fr && y >= fr && x <= sheetW - fr && y <= sheetH - fr) {
        xs.append(x); ys.append(y);
        ws.append(pValley.v * u * (0.25 + 0.75 * min(2.2, pow(acc[k] / thr, 0.22) - 0.9)));
      } else if (xs.size() > 0) break;
      if (isBase[k] || recv[k] == k || done[k]) break;
      done[k] = true;
      k = recv[k];
    }
    int m = xs.size();
    if (m < 8) continue;
    float[] x = smoothArr(xs.array(), 6), y = smoothArr(ys.array(), 6), w = smoothArr(ws.array(), 6);
    for (int i = 0; i < m; i++) {
      w[i] = max(0.02, w[i] * min(1, (i + 1) / 24.0));
      addPoint(x[i], y[i], strokes.size());
    }
    strokes.add(new Stroke(x, y, w, true));
  }
}

float[] smoothArr(float[] a, int it) {
  for (int k = 0; k < it; k++) {
    float[] b = a.clone();
    for (int i = 1; i < a.length - 1; i++) b[i] = 0.25 * a[i - 1] + 0.5 * a[i] + 0.25 * a[i + 1];
    a = b;
  }
  return a;
}
