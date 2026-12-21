// ---------------- Landschaftsmodell ----------------
// Mancos Shale ist weicher Tonstein. Seine Form entsteht aus zwei Gegenspielern:
//
//   dz/dt = U  -  K * sqrt(A) * S  +  D * Laplace(z)
//           Hebung  Einschnitt durch Wasser    Hangkriechen
//                   (A Einzugsgebiet, S Gefälle)
//
// Hangkriechen rundet die Kämme, Wasser schneidet scharfe Kerben. sqrt(D/K) ist die Länge,
// ab der das Wasser gewinnt, und damit die Breite der Rücken.
//   Stufe 1 "Rücken": großes D, wenige breite Rücken und Haupttäler (grob -> fein gerechnet)
//   Stufe 2 "Rillen": kleines D, kurze Zeit: dicht stehende Rillen quer zu den Kämmen
// Längen und Höhen sind Anteile der langen Blattseite, das Bild ist also rasterunabhängig.

final float SIM_MARGIN = 0.14;     // simulierter Rand außerhalb des Blatts
final int   G_COARSE = 192;        // gröbste Stufe (Zellen auf der langen Seite)
final float DT = 0.05;             // Zeitschritt Stufe 1
final float DT_RILL = 0.02;        // Zeitschritt Stufe 2

int sx, sy;                        // aktuelles Simulationsraster
float cell, extW, extH;            // Zellgröße, Ausdehnung
float[] z, up, acc, fade, soft;          // soft: Weichheit des Tons, schwankt örtlich
boolean[] isBase;
int[] recv, order;
byte[] recvDiag, indeg;
int[] levelG;
int level, stepInLevel, stepsLevel, simSteps, simTotal, phase;   // phase 0 Rücken, 1 Rillen, 2 fertig
boolean simRunning = false;
int marginCells;

float longCells() { return max(gw, gh) - 1; }

void restartSim() {
  marginCells = round(SIM_MARGIN * longCells());
  float fine = 1.0 / longCells();
  extW = (gw - 1 + 2 * marginCells) * fine;
  extH = (gh - 1 + 2 * marginCells) * fine;

  IntList lv = new IntList();
  int g = G_COARSE;
  while (g < longCells() * 0.75) { lv.append(g); g *= 2; }
  lv.append((int) longCells());
  levelG = lv.array();
  simTotal = stepsFor(0);
  for (int i = 1; i < levelG.length; i++) simTotal += stepsFor(i);
  simTotal += rillSteps();
  simSteps = 0;
  phase = 0;
  z = null;
  enterLevel(0);
  simRunning = true;
  mapsDirty = true;
}

int stepsFor(int lv) { return lv == 0 ? max(1, round(pTime.v / DT)) : (lv == levelG.length - 1 ? 6 : 14); }
int rillSteps() { return round(pRill.v * 0.3 / DT_RILL); }

void enterLevel(int lv) {
  level = lv;
  stepInLevel = 0;
  stepsLevel = stepsFor(lv);
  int ox = sx, oy = sy;
  if (lv == levelG.length - 1) { sx = gw + 2 * marginCells; sy = gh + 2 * marginCells; }
  else { sx = round(extW * levelG[lv]) + 1; sy = round(extH * levelG[lv]) + 1; }
  cell = extW / (sx - 1);
  int n = sx * sy;
  final float[] oldZ = z;
  final int oldX = ox, oldY = oy;
  z = new float[n]; up = new float[n]; acc = new float[n]; soft = new float[n]; fade = new float[n];
  isBase = new boolean[n]; recv = new int[n]; order = new int[n];
  recvDiag = new byte[n]; indeg = new byte[n];

  final int seed = pSeed.i();
  final float me = pMeander.v;
  final float mf = min(90, levelG[lv] / 14.0), ma = me * 0.22 / mf;   // Mäander: Wellenzahl und Auslenkung der Stufe
  final float marg = marginCells / longCells();
  final float ws = pWashW.v * 0.006, freq = pScale.v;
  final float wild = pWild.v, stretch = pDirS.v;
  final float ca = cos(radians(pDir.v)), sa = -sin(radians(pDir.v));
  parallelRows(sy, new RowJob() { public void row(int j) {
    for (int i = 0; i < sx; i++) {
      int k = j * sx + i;
      float x = i * cell - marg, y = j * cell - marg;
      // Verwirbelung, damit Kämme und Wash nicht zu glatt laufen
      float qx = x + 0.10 * fbm(x * 3 + 9.1, y * 3 + 2.7, 3, seed + 11);
      float qy = y + 0.10 * fbm(x * 3 + 4.4, y * 3 + 8.3, 3, seed + 12);
      // Kammrichtung: entlang (ca, sa) gestreckt
      float a = (qx * ca + qy * sa) / stretch, b = -qx * sa + qy * ca;
      // Hebung: ungleich verteilt, dadurch hohe Kämme neben flachen Ausläufern
      float u = 0.62 + wild * 1.5 * fbm(a * freq, b * freq, 3, seed + 21);
      // Wash: Nulllinie eines sehr weichen Rauschens = lange, mäandernde Linie
      float w = 1;
      fade[k] = 1;
      if (ws > 0) {
        float e = 0.008;
        float wn = washField(x, y, seed);
        float gx = (washField(x + e, y, seed) - wn) / e, gy = (washField(x, y + e, seed) - wn) / e;
        float d = abs(wn) / max(0.25, sqrt(gx * gx + gy * gy));   // ungefährer Abstand
        float width = ws * (0.25 + 2.2 * smooth01(-0.1, 0.6, gnoise(x * 4, y * 4, seed + 41)));
        if (d < max(width, cell * 0.8)) isBase[k] = true;
        fade[k] = smooth01(width, width + 0.022, d);              // am Wash bleibt das Gelände liegen
        w = 0.12 + 0.88 * smooth01(0, 0.09 + width, d);           // flacher Hangfuß
      }
      up[k] = max(0.05, u) * w;
      if (i == 0 || j == 0 || i == sx - 1 || j == sy - 1) isBase[k] = true;
      if (oldZ == null) z[k] = 0.002 * hash01(i, j, seed);
      else {
        // beim Verfeinern leicht verbiegen, damit gerade Talstücke zu pendeln beginnen
        float am = ma * fade[k] * (oldX - 1) / extW;
        float ox2 = i * (oldX - 1.0) / (sx - 1) + am * bend(x, y, mf, seed + 81 + lv * 7);
        float oy2 = j * (oldY - 1.0) / (sy - 1) + am * bend(x, y, mf, seed + 84 + lv * 7);
        z[k] = sampleOld(oldZ, oldX, oldY, constrain(ox2, 0, oldX - 1), constrain(oy2, 0, oldY - 1));
      }
      soft[k] = exp(me * (0.9 * gnoise(x * 23, y * 23, seed + 91) + 0.9 * gnoise(x * 57, y * 57, seed + 92) + 0.7 * gnoise(x * 140, y * 140, seed + 93)));
      if (isBase[k]) z[k] = 0;
    }
  } });
  drainPits();
}

float bend(float x, float y, float f, int s) {
  return gnoise(x * f, y * f, s) + 0.6 * gnoise(x * f * 0.43, y * f * 0.43, s + 1) * 2;
}

float washField(float x, float y, int seed) {
  float me = pMeander.v;                 // auch der Wash pendelt, sonst liefe er streckenweise gerade
  float qx = x + me * (0.022 * gnoise(x * 6.5, y * 6.5, seed + 33) + 0.009 * gnoise(x * 17, y * 17, seed + 34));
  float qy = y + me * (0.022 * gnoise(x * 6.5, y * 6.5, seed + 35) + 0.009 * gnoise(x * 17, y * 17, seed + 36));
  return fbm(qx * 0.8 + 3.3, qy * 0.8 + 6.1, 3, seed + 31);
}

// Kubischer B-Spline: ohne Knicke zwischen den Stufen
float sampleOld(float[] a, int w, int hh, float x, float y) {
  int i = (int) x, j = (int) y;
  float u = x - i, v = y - j, sum = 0;
  float[] wx = bsp(u), wy = bsp(v);
  for (int m = 0; m < 4; m++) {
    int jj = constrain(j + m - 1, 0, hh - 1) * w;
    for (int n = 0; n < 4; n++) sum += wy[m] * wx[n] * a[jj + constrain(i + n - 1, 0, w - 1)];
  }
  return sum;
}

float[] bsp(float t) {
  float t2 = t * t, t3 = t2 * t;
  return new float[] { (1 - 3 * t + 3 * t2 - t3) / 6, (4 - 6 * t2 + 3 * t3) / 6, (1 + 3 * t + 3 * t2 - 3 * t3) / 6, t3 / 6 };
}

// Ein Simulationsschritt; wird aus draw() aufgerufen
void simStep() {
  if (phase == 0) {
    float D = sq(pRidge.v * 0.01);
    float U = pRelief.v * 1.25 * pRidge.v * 0.01;
    if (sx * sy < 130000 || stepInLevel % 7 == 0) drainPits();
    route(simSteps);
    incise(1.0, DT, U);
    diffuse(D * DT / (cell * cell));
    simSteps++;
    if (++stepInLevel >= stepsLevel) {
      if (level < levelG.length - 1) enterLevel(level + 1);
      else {
        phase = 1; stepInLevel = 0; stepsLevel = rillSteps();
        meander();
        roughen();
      }
    }
  } else if (phase == 1) {
    if (stepInLevel < stepsLevel) {
      if (stepInLevel % 8 == 0) drainPits();
      route(simSteps);
      incise(1.0, DT_RILL, 0);
      float Lr = pRillW.v * 0.0004;
      diffuse(Lr * Lr * DT_RILL / (cell * cell));
      simSteps++;
      stepInLevel++;
    }
    if (stepInLevel >= stepsLevel) {
      phase = 2;
      simRunning = false;
    }
  }
  if (!simRunning) finishSim();
}

// Letzte Verbiegung vor den Rillen: das fertige Gelände wird in drei Wellenlängen verschoben.
// Danach wird nur noch fein eingeschnitten, die Täler strecken sich also nicht wieder gerade.
void meander() {
  if (pMeander.v <= 0) return;
  final float[] old = z;
  final float[] o = new float[z.length];
  final int seed = pSeed.i();
  final float marg = marginCells / longCells(), me = pMeander.v * 1.3;
  final float f1 = 15, f2 = 34, f3 = 80;
  parallelRows(sy, new RowJob() { public void row(int j) {
    for (int i = 0; i < sx; i++) {
      int k = j * sx + i;
      float x = i * cell - marg, y = j * cell - marg, a = me * fade[k] / cell;
      float dx = 0.0060 * gnoise(x * f1, y * f1, seed + 111) + 0.0036 * gnoise(x * f2, y * f2, seed + 112) + 0.0013 * gnoise(x * f3, y * f3, seed + 113);
      float dy = 0.0060 * gnoise(x * f1, y * f1, seed + 114) + 0.0036 * gnoise(x * f2, y * f2, seed + 115) + 0.0013 * gnoise(x * f3, y * f3, seed + 116);
      o[k] = isBase[k] ? 0 : sampleOld(old, sx, sy, constrain(i + a * dx, 0, sx - 1), constrain(j + a * dy, 0, sy - 1));
    }
  } });
  z = o;
}

// Unebenheiten der Kruste: Keime, an denen die Rillen ansetzen (rasterunabhängig)
void roughen() {
  final int seed = pSeed.i();
  final float f = 1.0 / (pRillW.v * 0.0022), am = pRillW.v * 0.00011;
  parallelRows(sy, new RowJob() { public void row(int j) {
    for (int i = 0; i < sx; i++) {
      int k = j * sx + i;
      if (!isBase[k]) z[k] += am * (gnoise(i * cell * f, j * cell * f, seed + 51) + 0.6 * gnoise(i * cell * f * 0.37, j * cell * f * 0.37, seed + 52));
    }
  } });
}

// Abflussrichtung: steilste Richtung (D-infinity), auf zwei Nachbarn ausgewürfelt.
// Der Würfel wechselt je Schritt, so entstehen keine 45-Grad-Rasterspuren.
void route(final int salt) {
  final int[] cx = { 1, 0, -1, 0 }, cy = { 0, 1, 0, -1 };
  final boolean dice = salt >= 0;
  parallelRows(sy, new RowJob() { public void row(int j) {
    for (int i = 0; i < sx; i++) {
      int k = j * sx + i;
      recv[k] = k;
      recvDiag[k] = 0;
      if (isBase[k]) continue;
      float e0 = z[k], best = 0, bp = 0;
      int bc = -1, bd = -1;
      for (int q = 0; q < 4; q++) {
        int c = k + cx[q] + cy[q] * sx;
        for (int side = 1; side <= 3; side += 2) {
          int q2 = (q + side) & 3;
          int d = c + cx[q2] + cy[q2] * sx;
          float s1 = e0 - z[c], s2 = z[c] - z[d], s, p;
          if (s2 <= 0) { p = 0; s = s1; }
          else if (s2 >= s1) { p = 1; s = (e0 - z[d]) * 0.70711; }
          else { p = s2 / s1; s = sqrt(s1 * s1 + s2 * s2); }
          if (s > best) { best = s; bc = c; bd = d; bp = p; }
        }
      }
      if (bc < 0) continue;
      float r = dice ? hash01(i, j, salt) : 0.5;
      boolean diag = r < bp;
      if (diag && z[bd] >= e0) diag = false;
      if (!diag && z[bc] >= e0) diag = true;
      recv[k] = diag ? bd : bc;
      recvDiag[k] = (byte) (diag ? 1 : 0);
    }
  } });
  // Reihenfolge von den Quellen zur Mündung, dabei Einzugsgebiete aufsummieren
  int n = sx * sy;
  float a0 = cell * cell;
  Arrays.fill(indeg, (byte) 0);
  Arrays.fill(acc, a0);
  for (int k = 0; k < n; k++) if (recv[k] != k) indeg[recv[k]]++;
  int tail = 0;
  for (int k = 0; k < n; k++) if (indeg[k] == 0) order[tail++] = k;
  for (int headI = 0; headI < tail; headI++) {
    int k = order[headI], r = recv[k];
    if (r == k) continue;
    acc[r] += acc[k];
    if (--indeg[r] == 0) order[tail++] = r;
  }
}

// Einschnitt, implizit gelöst (Braun & Willett 2013): stabil auch bei großen Zeitschritten
void incise(float K, float dt, float U) {
  for (int o = sx * sy - 1; o >= 0; o--) {
    int k = order[o], r = recv[k];
    if (isBase[k]) continue;
    float v = z[k] + U * dt * up[k];
    if (r != k && v > z[r]) {
      float f = K * soft[k] * dt * sqrt(acc[k]) / (recvDiag[k] == 1 ? cell * 1.41421 : cell);
      v = (v + f * z[r]) / (1 + f);
    }
    z[k] = v;
  }
}

// Hangkriechen, implizit: erst Zeilen, dann Spalten (tridiagonal)
void diffuse(final float r) {
  final int nmax = max(sx, sy);
  final float[] cp = new float[nmax], inv = new float[nmax];
  inv[0] = 1 / (1 + r);
  cp[0] = -r * inv[0];
  for (int i = 1; i < nmax; i++) {
    inv[i] = 1 / (1 + 2 * r + r * cp[i - 1]);
    cp[i] = -r * inv[i];
  }
  parallelRows(sy, new RowJob() { public void row(int j) {
    int o = j * sx;
    z[o] *= inv[0];
    for (int i = 1; i < sx; i++) z[o + i] = (z[o + i] + r * z[o + i - 1]) * inv[i];
    for (int i = sx - 2; i >= 0; i--) z[o + i] -= cp[i] * z[o + i + 1];
  } });
  final int BL = 64;
  parallelRows((sx + BL - 1) / BL, new RowJob() { public void row(int b) {
    int x0 = b * BL, x1 = min(sx, x0 + BL);
    for (int x = x0; x < x1; x++) z[x] *= inv[0];
    for (int j = 1; j < sy; j++) {
      int o = j * sx;
      for (int x = x0; x < x1; x++) z[o + x] = (z[o + x] + r * z[o - sx + x]) * inv[j];
    }
    for (int j = sy - 2; j >= 0; j--) {
      int o = j * sx;
      for (int x = x0; x < x1; x++) z[o + x] -= cp[j] * z[o + sx + x];
    }
  } });
  for (int k = 0; k < z.length; k++) if (isBase[k]) z[k] = 0;
}

// Mulden entwässern (Priority-Flood mit Durchbruch, nach Lindsay 2016).
// Auffüllen ergäbe ebene Flächen ohne Gefälle, auf denen die Täler gerade am Raster entlang
// laufen. Stattdessen wird der Auslauf entlang des tiefsten Wegs eingeschnitten.
void drainPits() {
  int n = sx * sy;
  int[] from = new int[n];
  Arrays.fill(from, -1);
  long[] hp = new long[n + 1];
  int hn = 0;
  for (int k = 0; k < n; k++) if (isBase[k]) { from[k] = k; hn = heapPush(hp, hn, heapKey(z[k], k)); }
  float eps = cell * 0.0001;
  while (hn > 0) {
    int k = (int) hp[1];
    hn = heapPop(hp, hn);
    int x = k % sx, y = k / sx;
    for (int dy = -1; dy <= 1; dy++) {
      int yy = y + dy;
      if (yy < 0 || yy >= sy) continue;
      for (int dx = -1; dx <= 1; dx++) {
        int xx = x + dx;
        if (xx < 0 || xx >= sx) continue;
        int m = yy * sx + xx;
        if (from[m] >= 0) continue;
        from[m] = k;
        if (z[m] <= z[k]) {
          // Weg zum Auslauf tiefer legen, bis er von selbst fällt
          float v = z[m];
          int c = k;
          while (!isBase[c] && z[c] >= v) {
            v -= eps;
            z[c] = v;
            c = from[c];
          }
          if (isBase[c] && z[m] <= z[c]) {      // tiefer als der Wash: anheben
            float w = z[c];
            int steps = 0;
            for (int q = m; q != c; q = from[q]) steps++;
            for (int q = m; q != c; q = from[q]) z[q] = max(z[q], w + eps * steps--);
          }
        }
        hn = heapPush(hp, hn, heapKey(z[m], m));
      }
    }
  }
}

long heapKey(float v, int k) { return ((long) Float.floatToIntBits(max(0, v)) << 32) | k; }

int heapPush(long[] a, int n, long v) {
  int i = ++n;
  while (i > 1 && a[i >> 1] > v) { a[i] = a[i >> 1]; i >>= 1; }
  a[i] = v;
  return n;
}

int heapPop(long[] a, int n) {
  long v = a[n--];
  int i = 1;
  while (2 * i <= n) {
    int c = 2 * i;
    if (c < n && a[c + 1] < a[c]) c++;
    if (a[c] >= v) break;
    a[i] = a[c];
    i = c;
  }
  a[i] = v;
  return n;
}

// Blattausschnitt aus dem Simulationsraster holen (auch als Zwischenstand)
void cropToSheet() {
  final float m = marginCells / longCells(), fine = 1.0 / longCells();
  final boolean exact = level == levelG.length - 1;
  parallelRows(gh, new RowJob() { public void row(int j) {
    for (int i = 0; i < gw; i++) {
      if (exact) h[j * gw + i] = z[(j + marginCells) * sx + i + marginCells];
      else h[j * gw + i] = sampleOld(z, sx, sy, (m + i * fine) / cell, (m + j * fine) / cell);
    }
  } });
}

void finishSim() {
  diffuse(0.12);                     // letzte Rasterstufen glätten
  drainPits();
  route(-1);
  mapsDirty = true;
}
