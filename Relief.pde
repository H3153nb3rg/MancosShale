// ---------------- Relief: Schummerung in Ausgabeauflösung ----------------
// Normale aus kubischem B-Spline, dazu Bodenkorn und Brocken in mm. Vorschau und Druck
// zeigen daher dasselbe Bild, nur feiner aufgelöst.

ArrayList<float[]> rocks = new ArrayList<float[]>();   // x, y, r (mm), Tonwert, Form

void placeRocks() {
  rocks.clear();
  int seed = pSeed.i() + 77;
  int n = round(pRocks.v * 9000);
  float mm = longCells() / max(sheetW, sheetH), u = max(sheetW, sheetH) / 594.0;
  for (int i = 0; i < n; i++) {
    float x = hash01(i, 1, seed) * sheetW, y = hash01(i, 2, seed) * sheetH;
    float cl = fbm(x / max(sheetW, sheetH) * 7, y / max(sheetW, sheetH) * 7, 3, seed);
    float cr = bilin(crestMap, x * mm, y * mm), sl = bilin(slopeMap, x * mm, y * mm);
    float p = smooth01(0.02, 0.32, cl) * smooth01(-1.5, 0.3, cr) * (0.15 + 0.85 * smooth01(0.1, 0.5, sl));
    if (hash01(i, 3, seed) > p) continue;
    float q = hash01(i, 4, seed);
    rocks.add(new float[] { x, y, (0.18 + 0.75 * q * q * q * q) * u, hash01(i, 5, seed), hash01(i, 6, seed) });
  }
}

void renderRelief(final int W, final int H, RowSink sink, boolean verbose) {
  placeRocks();
  final float s = W / sheetW, fr = pFrame.v;
  final float toCell = longCells() / max(sheetW, sheetH) / s;
  final float zs = zScale(), px = 1 / s;
  final int seed = pSeed.i();
  final float grain = pGrain.v, strata = pStrata.v, warm = pWarm.v;
  final int[] ramp = PALS[pPal.i()];
  final int accent = ACCENTS[pPal.i()], paper = PAPER;
  final float ld = max(sheetW, sheetH), u = ld / 594.0;
  final int fx0 = round(fr * s), fy0 = round(fr * s), fx1 = W - fx0, fy1 = H - fy0;
  float mx = 0;
  for (float v : h) mx = max(mx, v);
  final float hm = max(0.000001, mx);
  int band = min(BAND_ROWS, H);
  final int[] out = new int[W * band];
  int t0 = millis();
  for (int y0 = 0; y0 < H; y0 += band) {
    final int rows = min(band, H - y0), yb = y0;
    parallelRows(rows, new RowJob() { public void row(int r) {
      int yy = yb + r;
      float[] g = new float[3];
      for (int xx = 0; xx < W; xx++) {
        int o = r * W + xx;
        if (xx < fx0 || xx >= fx1 || yy < fy0 || yy >= fy1) { out[o] = paper; continue; }
        float mxx = (xx + 0.5) * px, myy = (yy + 0.5) * px;
        float cx = (xx + 0.5) * toCell, cy = (yy + 0.5) * toCell;
        splineGrad(cx, cy, g);
        float gx = g[1] * zs, gy = g[2] * zs;
        float sh = bilin(shadowMap, cx, cy), cr = bilin(crestMap, cx, cy);
        float spk = 0;
        if (grain > 0) {
          // Bodenkorn als kleine Neigungsstörung, feinste Stufe nur wenn auflösbar
          float a = grain * 0.30, f1 = 0.55 / u, f2 = 1.7 / u;
          gx += a * gnoise(mxx * f1, myy * f1, seed + 61) + a * gnoise(mxx * f2, myy * f2, seed + 62);
          gy += a * gnoise(mxx * f1, myy * f1, seed + 63) + a * gnoise(mxx * f2, myy * f2, seed + 64);
          float f3 = 4.2 / u;
          spk = gnoise(mxx * f3, myy * f3, seed + 65) * grain * 0.045 * constrain(s / f3 * 0.5, 0, 1);
        }
        float t = toneOf(gx, gy, sh, cr) + spk;
        // Gesteinsbänder: Tonsteinlagen, an der Höhe orientiert
        float bandv = 0;
        if (strata > 0) {
          float zz = g[0] / hm * 7 + 0.5 * fbm(mxx / ld * 5, myy / ld * 5, 3, seed + 71);
          bandv = gnoise(zz * 1.7, 3.3, seed + 72);
          t += strata * 0.10 * bandv;
        }
        int c = rampColor(ramp, t);
        // warme Kruste auf Kämmen und im Wash
        float lit = smooth01(0.35, 0.8, t);
        float wm = max(0.9 * smooth01(0.5, 2.0, cr), 0.45 * (1 - smooth01(0.0, 0.05, g[0] / hm)));
        wm = wm * (0.55 + 0.9 * fbm(mxx / ld * 6, myy / ld * 6, 4, seed + 73)) * lit * warm;
        wm += max(0, -bandv) * strata * 0.25 * lit;
        out[o] = mulTint(c, accent, constrain(wm, 0, 0.9));
      }
    } });
    stampRocks(out, W, yb, rows, s, fx0, fy0, fx1, fy1, ramp);
    sink.put(y0, rows, W, out);
    if (verbose) println("  Zeilen " + (y0 + rows) + " / " + H + "  (" + (millis() - t0) / 1000 + " s)");
  }
}

// Höhe und Gefälle (je Zelle) aus kubischem B-Spline
void splineGrad(float x, float y, float[] g) {
  int i = floor(x), j = floor(y);
  float u = x - i, v = y - j;
  float u2 = u * u, v2 = v * v, u3 = u2 * u, v3 = v2 * v;
  float a0 = (1 - 3 * u + 3 * u2 - u3) / 6, a1 = (4 - 6 * u2 + 3 * u3) / 6, a2 = (1 + 3 * u + 3 * u2 - 3 * u3) / 6, a3 = u3 / 6;
  float d0 = -(1 - 2 * u + u2) / 2, d1 = (3 * u2 - 4 * u) / 2, d2 = (1 + 2 * u - 3 * u2) / 2, d3 = u2 / 2;
  float z0 = 0, zx = 0, zy = 0;
  for (int m = 0; m < 4; m++) {
    int o = constrain(j + m - 1, 0, gh - 1) * gw;
    float p0 = h[o + constrain(i - 1, 0, gw - 1)], p1 = h[o + constrain(i, 0, gw - 1)];
    float p2 = h[o + constrain(i + 1, 0, gw - 1)], p3 = h[o + constrain(i + 2, 0, gw - 1)];
    float q = a0 * p0 + a1 * p1 + a2 * p2 + a3 * p3;
    float qx = d0 * p0 + d1 * p1 + d2 * p2 + d3 * p3;
    float wv, dv;
    if (m == 0) { wv = (1 - 3 * v + 3 * v2 - v3) / 6; dv = -(1 - 2 * v + v2) / 2; }
    else if (m == 1) { wv = (4 - 6 * v2 + 3 * v3) / 6; dv = (3 * v2 - 4 * v) / 2; }
    else if (m == 2) { wv = (1 + 3 * v + 3 * v2 - 3 * v3) / 6; dv = (1 + 2 * v - 3 * v2) / 2; }
    else { wv = v3 / 6; dv = v2 / 2; }
    z0 += wv * q; zx += wv * qx; zy += dv * q;
  }
  g[0] = z0; g[1] = zx; g[2] = zy;
}

int rampColor(int[] st, float t) {
  t = constrain(t, 0, 1);
  float f = t * (st.length - 1);
  int i = min(st.length - 2, (int) f);
  return mixRgb(st[i], st[i + 1], f - i);
}

int mixRgb(int a, int b, float t) {
  float r = ((a >> 16) & 255) * (1 - t) + ((b >> 16) & 255) * t;
  float g = ((a >> 8) & 255) * (1 - t) + ((b >> 8) & 255) * t;
  float bl = (a & 255) * (1 - t) + (b & 255) * t;
  return ((int) (r + 0.5) << 16) | ((int) (g + 0.5) << 8) | (int) (bl + 0.5);
}

// Farbton Richtung Akzent verschieben, Helligkeit behalten
int mulTint(int c, int a, float t) {
  float la = 0.3 * ((a >> 16) & 255) + 0.59 * ((a >> 8) & 255) + 0.11 * (a & 255);
  float lc = 0.3 * ((c >> 16) & 255) + 0.59 * ((c >> 8) & 255) + 0.11 * (c & 255);
  float k = lc / max(1, la);
  int r = min(255, (int) (((a >> 16) & 255) * k)), g = min(255, (int) (((a >> 8) & 255) * k)), b = min(255, (int) ((a & 255) * k));
  return mixRgb(c, (r << 16) | (g << 8) | b, t);
}

// Brocken: kleine Kuppe mit Licht- und Schattenseite, dazu Schlagschatten
void stampRocks(int[] out, int W, int y0, int rows, float s, int fx0, int fy0, int fx1, int fy1, int[] ramp) {
  float hl = max(0.001, sqrt(lx * lx + ly * ly)), ux = lx / hl, uy = ly / hl;
  float mm = longCells() / max(sheetW, sheetH);
  for (float[] q : rocks) {
    float x = q[0] * s, y = q[1] * s, r = q[2] * s;
    float reach = r * 3.2 + 1;
    if (y + reach < y0 || y - reach > y0 + rows) continue;
    float lit = 1 - 0.85 * bilin(shadowMap, q[0] * mm, q[1] * mm);
    int xa = max(fx0, floor(x - reach)), xb = min(fx1 - 1, ceil(x + reach));
    int ya = max(max(fy0, y0), floor(y - reach)), yb = min(min(fy1, y0 + rows) - 1, ceil(y + reach));
    float cov = min(1, r * 1.2);                 // sehr kleine Brocken blass statt flimmernd
    for (int yy = ya; yy <= yb; yy++) {
      for (int xx = xa; xx <= xb; xx++) {
        float dx = xx + 0.5 - x, dy = yy + 0.5 - y;
        float al = -(dx * ux + dy * uy), ac = dx * uy - dy * ux;   // al > 0: vom Licht weg
        float wob = 1 + 0.22 * sin(3 * atan2(dy, dx) + q[4] * 6.28);
        float d = sqrt(dx * dx + dy * dy) / wob;
        int o = (yy - y0) * W + xx;
        float sha = constrain(r * 0.9 - abs(ac) + 0.5, 0, 1) * constrain((r * 2.6 - al) / r, 0, 1) * (al > 0 ? 1 : 0);
        if (sha > 0) out[o] = mixRgb(out[o], ramp[0], sha * 0.75 * lit * cov);
        float a = constrain(r - d + 0.5, 0, 1);
        if (a > 0) {
          float nl = constrain(0.45 - 0.55 * al / max(0.5, r), 0, 1) * (0.3 + 0.7 * lit);
          out[o] = mixRgb(out[o], rampColor(ramp, 0.12 + 0.62 * nl + 0.12 * (q[3] - 0.5)), a * cov);
        }
      }
    }
  }
}
