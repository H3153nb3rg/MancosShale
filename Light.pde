// ---------------- Licht: Schlagschatten, Kämme, Mulden, Tonwert ----------------

float[] shadowMap, crestMap, toneMap, slopeMap;   // je gw x gh
float lx, ly, lz;                       // Richtung zum Licht (y nach unten)

void ensureMaps() {
  if (!mapsDirty) return;
  cropToSheet();
  computeMaps();
  mapsDirty = false;
  linesDirty = true;
  contoursDirty = true;
  renderDirty = true;
}

float zScale() { return pExag.v * longCells(); }   // Höhe in Zellen

void computeMaps() {
  final int n = gw * gh;
  shadowMap = new float[n]; crestMap = new float[n]; toneMap = new float[n]; slopeMap = new float[n];
  float la = radians(pLight.v), el = radians(pElev.v);
  lx = cos(la) * cos(el); ly = -sin(la) * cos(el); lz = sin(el);
  final float dx = cos(la), dy = -sin(la), te = tan(el);
  final float zs = zScale();
  float mx = 0;
  for (float v : h) mx = max(mx, v);
  final float hmax = mx * zs;

  // Schlagschatten: Strahl zum Licht, Halbschatten wächst mit dem Abstand
  parallelRows(gh, new RowJob() { public void row(int j) {
    for (int i = 0; i < gw; i++) {
      float z0 = h[j * gw + i] * zs, occ = 0, t = 1.5;
      while (occ < 1) {
        float x = i + dx * t, y = j + dy * t;
        if (x < 0 || y < 0 || x > gw - 1 || y > gh - 1 || z0 + t * te > hmax) break;
        float over = bilin(h, x, y) * zs - z0 - t * te;
        if (over > 0) occ = max(occ, over / (0.6 + 0.10 * t));
        t += 1 + t * 0.02;
      }
      shadowMap[j * gw + i] = min(1, occ);
    }
  } });
  float[] tmp = new float[n];
  boxBlur3(shadowMap, tmp, gw, gh, max(1, round(longCells() * 0.0007)));

  // Kämme (> 0) und Kerben (< 0): Höhe gegen die weichgezeichnete Umgebung
  float[] b = h.clone();
  boxBlur3(b, tmp, gw, gh, max(1, round(longCells() * 0.009)));
  double s2 = 0;
  for (int k = 0; k < n; k++) { crestMap[k] = h[k] - b[k]; s2 += crestMap[k] * crestMap[k]; }
  float sd = max(0.0000001, (float) Math.sqrt(s2 / n));
  for (int k = 0; k < n; k++) crestMap[k] /= sd;

  parallelRows(gh, new RowJob() { public void row(int j) {
    int j0 = max(j - 1, 0), j1 = min(j + 1, gh - 1);
    for (int i = 0; i < gw; i++) {
      int i0 = max(i - 1, 0), i1 = min(i + 1, gw - 1), k = j * gw + i;
      float gx = (h[j * gw + i1] - h[j * gw + i0]) / (i1 - i0) * zs;
      float gy = (h[j1 * gw + i] - h[j0 * gw + i]) / (j1 - j0) * zs;
      toneMap[k] = toneOf(gx, gy, shadowMap[k], crestMap[k]);
      slopeMap[k] = sqrt(gx * gx + gy * gy);
    }
  } });
}

// Tonwert 0 (tiefer Schatten) .. 1 (volles Licht) aus Gefälle, Schatten und Lage
float toneOf(float gx, float gy, float sh, float crest) {
  float inv = 1 / sqrt(gx * gx + gy * gy + 1);
  float side = (-gx * lx - gy * ly) * inv;                  // -1 vom Licht weg .. +1 zum Licht
  float d = max(0, side + lz * inv);
  float sky = 0.17 + 0.09 * inv + 0.15 * side;  // Himmelslicht zeichnet auch im Schatten
  float cav = crest < 0 ? 1 - 0.34 * smooth01(0.2, 3.0, -crest) : 1;
  float v = (sky + 0.86 * d * (1 - pShStr.v * sh)) * cav;
  v = (v - 0.5) * pContr.v + 0.5 + pBright.v;
  // weiche Enden: Zeichnung in Tiefen und Lichtern statt hartem Abschneiden
  if (v < 0.2) v = 0.2 * exp((v - 0.2) / 0.2);
  else if (v > 0.8) v = 1 - 0.2 * exp((0.8 - v) / 0.2);
  return constrain(v, 0, 1);
}
