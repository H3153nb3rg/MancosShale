/*
 * MancosShale – generative Badlands nach Luftbildern des Mancos Shale
 *
 *   Landschaft  Hebung, Einschnitt durch Wasser und Hangkriechen formen runde Rücken und
 *               scharfe Kerben; danach schneiden sich dicht stehende Rillen in die Hänge
 *   Licht       tief stehende Sonne, Schlagschatten, Kämme und Mulden -> Tonwert
 *   Darstellung 1 Relief    fotonah, bis A2 @ 360 dpi und mehr
 *               2 Linien    Falllinien und Talkerben als Vektorgrafik
 *               3 Papercut  gestapelte Papierformen aus Licht oder Höhe
 *
 * Tabs: Landscape (Modell), Light, Relief, Lines, Contours (Papercut), Render, Export, Noise
 *
 * Tasten:
 *   Auf/Ab        Parameter wählen         Tab  nächste Gruppe
 *   Links/Rechts  Wert ändern (Shift = x10)
 *   1 2 3         Relief / Linien / Papercut
 *   R             neuer Seed        E  neu berechnen        Leertaste  Pause
 *   H             HUD ein/aus
 *   T  TIFF   P  PNG   S  SVG (Linien, Papercut)   M  Höhenkarte   X  alles
 */

import java.util.Locale;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.zip.CRC32;
import java.util.zip.Deflater;
import java.util.zip.DeflaterOutputStream;
import java.io.FileOutputStream;
import java.io.BufferedOutputStream;
import java.io.DataOutputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.util.concurrent.atomic.AtomicInteger;

// ---------------- Konstanten ----------------
final float EDGE_MM           = 0.3;    // Breite der Kantenlichter (Papercut)
final float MIN_POINT_DIST_MM = 0.05;   // Punktausdünnung der Pfade
final int   BAND_ROWS         = 256;    // Zeilen pro Render-Streifen
final int   HUD_W             = 352;

String[] FORMAT_NAMES = { "A4", "A3", "A2", "A1" };
float[][] FORMAT_MM   = { { 210, 297 }, { 297, 420 }, { 420, 594 }, { 594, 841 } };
int[]    GRID_OPTIONS = { 512, 768, 1024, 1536, 2048 };
String[] GRID_NAMES   = { "512", "768", "1024", "1536", "2048" };

final int LV_FORMAT = 0, LV_SIM = 1, LV_LIGHT = 2, LV_LINES = 3, LV_CONTOUR = 4, LV_RENDER = 5, LV_EXPORT = 6;

// Tiefer Schatten -> volles Licht. "Mancos" ist aus dem Luftbild gemessen.
String[] PAL_NAMES = { "Mancos", "Bentonit", "Moenkopi", "Mond", "Indigo" };
int[][] PALS = {
  { #20364A, #3F5262, #717A80, #9D9B92, #C2B9A3, #DBD1BA, #F5ECD8 },
  { #2B2A3F, #54465C, #86707A, #AE9A96, #C9BBAA, #DDD5C2, #F3EEDF },
  { #2C1F2B, #5A2E2C, #8E4A36, #B96F4C, #D69A6E, #E8C29A, #F7E3C6 },
  { #15171B, #35383D, #606368, #8D8F92, #B5B6B6, #D6D6D4, #F4F3F0 },
  { #101C3C, #1F3A66, #456A95, #7E9DBB, #B2C6D6, #DBE4E8, #F8F7F2 }
};
int[] ACCENTS = { #E3C184, #C98F7C, #F0B070, #C8C6C0, #E9DCC0 };   // warme Kruste
int PAPER = #FBFAF6;
String[] MODE_NAMES = { "Relief", "Linien", "Papercut" };
String[] MODE_FILE  = { "relief", "linien", "papercut" };

// ---------------- Parameter ----------------
class Param {
  String group, name;
  float v, min, max, step;
  boolean isInt;
  int level;
  String[] labels;

  Param(String group, String name, float v, float min, float max, float step, boolean isInt, int level) {
    this.group = group; this.name = name; this.v = v; this.min = min; this.max = max;
    this.step = step; this.isInt = isInt; this.level = level;
  }
  Param withLabels(String[] l) { labels = l; return this; }
  int i() { return round(v); }
  String show() {
    if (labels != null) return labels[constrain(round(v), 0, labels.length - 1)];
    if (isInt) return str(round(v));
    int dec = step >= 1 ? 0 : (step >= 0.1 ? 1 : (step >= 0.01 ? 2 : 3));
    return String.format(Locale.US, "%." + dec + "f", v);
  }
}

ArrayList<Param> params = new ArrayList<Param>();
Param pMode, pPal, pFrame, pFormat, pOrient, pDpi, pGrid;
Param pSeed, pRidge, pScale, pWild, pDir, pDirS, pRelief, pTime, pWashW, pMeander;
Param pRill, pRillW;
Param pLight, pElev, pExag, pShStr, pContr, pBright;
Param pGrain, pStrata, pWarm, pRocks;
Param pLineD, pLineW, pLineT, pValley, pValT, pGround;
Param pLayers, pField, pSimpl, pSmooth, pMinA, pShLen, pShSoft, pPcSh, pEdge;

Param addP(Param p) { params.add(p); return p; }

void initParams() {
  String B = "Bild", La = "Landschaft", Ri = "Rillen", Li = "Licht", Re = "Relief", Ln = "Linien", Pc = "Papercut";
  pMode   = addP(new Param(B, "Darstellung",      0, 0, 2, 1, true, LV_RENDER).withLabels(MODE_NAMES));
  pPal    = addP(new Param(B, "Palette",          0, 0, PAL_NAMES.length - 1, 1, true, LV_CONTOUR).withLabels(PAL_NAMES));
  pFormat = addP(new Param(B, "Format",           2, 0, FORMAT_NAMES.length - 1, 1, true, LV_FORMAT).withLabels(FORMAT_NAMES));
  pOrient = addP(new Param(B, "Ausrichtung",      1, 0, 1, 1, true, LV_FORMAT).withLabels(new String[] { "Hoch", "Quer" }));
  pFrame  = addP(new Param(B, "Passepartout mm",  30, 0, 100, 1, false, LV_LINES));
  pGrid   = addP(new Param(B, "Raster",           3, 0, GRID_OPTIONS.length - 1, 1, true, LV_FORMAT).withLabels(GRID_NAMES));
  pDpi    = addP(new Param(B, "Export dpi",       360, 72, 1200, 10, true, LV_EXPORT));

  pSeed   = addP(new Param(La, "Seed",            501, 0, 99999, 1, true, LV_SIM));
  pRidge  = addP(new Param(La, "Rückenbreite",    0.8, 0.4, 5, 0.1, false, LV_SIM));
  pRelief = addP(new Param(La, "Steilheit",       1.2, 0.2, 3, 0.05, false, LV_SIM));
  pTime   = addP(new Param(La, "Alter",           7.0, 1, 20, 0.5, false, LV_SIM));
  pScale  = addP(new Param(La, "Hebung Skala",    2.4, 0.5, 8, 0.1, false, LV_SIM));
  pWild   = addP(new Param(La, "Hebung Kontrast", 0.6, 0, 1.5, 0.05, false, LV_SIM));
  pDir    = addP(new Param(La, "Kammrichtung °",  330, 0, 355, 5, false, LV_SIM));
  pDirS   = addP(new Param(La, "Streckung",       1.6, 1, 5, 0.1, false, LV_SIM));
  pMeander = addP(new Param(La, "Mäander",        1.0, 0, 2.5, 0.05, false, LV_SIM));
  pWashW  = addP(new Param(La, "Wash Breite",     1.0, 0, 6, 0.1, false, LV_SIM));

  pRill   = addP(new Param(Ri, "Rillentiefe",     1.0, 0, 4, 0.05, false, LV_SIM));
  pRillW  = addP(new Param(Ri, "Rillenabstand",   2.5, 1, 8, 0.1, false, LV_SIM));

  pLight  = addP(new Param(Li, "Lichtwinkel °",   225, 0, 355, 5, false, LV_LIGHT));
  pElev   = addP(new Param(Li, "Sonnenhöhe °",    30, 8, 80, 1, false, LV_LIGHT));
  pExag   = addP(new Param(Li, "Überhöhung",      1.0, 0.2, 4, 0.05, false, LV_LIGHT));
  pShStr  = addP(new Param(Li, "Schlagschatten",  0.9, 0, 1, 0.05, false, LV_LIGHT));
  pContr  = addP(new Param(Li, "Kontrast",        1.3, 0.5, 2.5, 0.05, false, LV_LIGHT));
  pBright = addP(new Param(Li, "Helligkeit",      0.0, -0.4, 0.4, 0.01, false, LV_LIGHT));

  pGrain  = addP(new Param(Re, "Bodenkorn",       0.6, 0, 2, 0.05, false, LV_RENDER));
  pStrata = addP(new Param(Re, "Gesteinsbänder",  0.4, 0, 2, 0.05, false, LV_RENDER));
  pWarm   = addP(new Param(Re, "Warme Kruste",    0.8, 0, 1.5, 0.05, false, LV_RENDER));
  pRocks  = addP(new Param(Re, "Brocken",         0.5, 0, 3, 0.05, false, LV_RENDER));

  pLineD  = addP(new Param(Ln, "Linienabstand mm", 0.9, 0.4, 6, 0.05, false, LV_LINES));
  pLineW  = addP(new Param(Ln, "Linienbreite mm", 0.6, 0.05, 3, 0.05, false, LV_LINES));
  pLineT  = addP(new Param(Ln, "Bis Tonwert",     0.85, 0.1, 1, 0.01, false, LV_LINES));
  pValley = addP(new Param(Ln, "Talkerben mm",    0.7, 0, 4, 0.05, false, LV_LINES));
  pValT   = addP(new Param(Ln, "Kerben ab Größe", 4.0, 1, 20, 0.5, false, LV_LINES));
  pGround = addP(new Param(Ln, "Untergrund",      0, 0, 1, 1, true, LV_RENDER).withLabels(new String[] { "Papier", "Papercut" }));

  pField  = addP(new Param(Pc, "Formen aus",      0, 0, 1, 1, true, LV_CONTOUR).withLabels(new String[] { "Licht", "Höhe" }));
  pLayers = addP(new Param(Pc, "Lagen",           6, 1, 40, 1, true, LV_CONTOUR));
  pSimpl  = addP(new Param(Pc, "Vereinfachung mm", 2.0, 0, 20, 0.2, false, LV_CONTOUR));
  pSmooth = addP(new Param(Pc, "Glättung",        2, 0, 4, 1, true, LV_CONTOUR));
  pMinA   = addP(new Param(Pc, "Kleinteile mm²",  12, 0, 400, 2, false, LV_CONTOUR));
  pShLen  = addP(new Param(Pc, "Schattenlänge mm", 1.6, 0, 10, 0.1, false, LV_RENDER));
  pShSoft = addP(new Param(Pc, "Schattenweich mm", 1.4, 0, 10, 0.1, false, LV_RENDER));
  pPcSh   = addP(new Param(Pc, "Schattenstärke",  0.4, 0, 1, 0.05, false, LV_RENDER));
  pEdge   = addP(new Param(Pc, "Kantenlicht",     0.2, 0, 1, 0.05, false, LV_RENDER));
}

// ---------------- Zustand ----------------
float sheetW, sheetH;       // Blattgröße in mm
int gw, gh;                 // Raster des Blatts
float[] h;                  // Höhenfeld des Blatts
ArrayList<ArrayList<Loop>> layers = new ArrayList<ArrayList<Loop>>();
float[] levels = new float[0];
int loopCount = 0;
boolean mapsDirty = true, contoursDirty = true, renderDirty = true;

PImage preview;
int pw, ph, px0, py0;       // Vorschau-Rechteck
boolean showHud = true, shiftDown = false, paused = false;
int selIdx = 0;
long contourMs = 0, renderMs = 0, lineMs = 0;
int lastLive = 0;
String msg = "";
int msgUntil = 0;
int hudH = 700;
PFont hudFont;

// ---------------- Setup / Draw ----------------
void setup() {
  size(1400, 860);
  surface.setTitle("MancosShale");
  hudFont = createFont("Monospaced", 12);
  initParams();
  applyFormat();
}

void applyFormat() {
  float[] f = FORMAT_MM[pFormat.i()];
  boolean landscape = pOrient.i() == 1;
  sheetW = landscape ? f[1] : f[0];
  sheetH = landscape ? f[0] : f[1];
  int gl = GRID_OPTIONS[pGrid.i()];
  if (sheetW >= sheetH) { gw = gl; gh = max(8, round(gl * sheetH / sheetW)); }
  else                  { gh = gl; gw = max(8, round(gl * sheetW / sheetH)); }
  h = new float[gw * gh];
  layoutPreview();
  restartSim();
}

void layoutPreview() {
  int left = showHud ? HUD_W : 0;
  float s = min((width - left - 30) / sheetW, (height - 30) / sheetH);
  pw = round(sheetW * s);
  ph = round(sheetH * s);
  px0 = left + (width - left - pw) / 2;
  py0 = (height - ph) / 2;
  renderDirty = true;
}

int exportW() { return round(sheetW / 25.4 * pDpi.i()); }
int exportH() { return round(sheetH / 25.4 * pDpi.i()); }

void draw() {
  background(24);
  if (simRunning && !paused) {
    int t = millis();
    while (simRunning && millis() - t < 60) simStep();
    if (simRunning && millis() - lastLive > 700) {   // Zwischenstand zeigen, immer als Relief
      int m = pMode.i();
      pMode.v = 0;
      mapsDirty = true;
      preview = renderPreview(pw, ph);
      pMode.v = m;
      mapsDirty = true;
      lastLive = millis();
    }
  }
  if (!simRunning && (renderDirty || mapsDirty || preview == null)) {
    long t = millis();
    preview = renderPreview(pw, ph);
    renderMs = millis() - t;
    renderDirty = false;
  }
  if (preview != null) image(preview, px0, py0, pw, ph);
  if (showHud) drawHud();
}

// ---------------- HUD ----------------
void drawHud() {
  textFont(hudFont);
  textAlign(LEFT, TOP);
  noStroke();
  fill(0, 175);
  rect(6, 6, HUD_W - 8, hudH, 6);
  int x = 14, y = 12, lh = 15;
  String lastGroup = "";
  String selGroup = params.get(selIdx).group;
  for (int i = 0; i < params.size(); i++) {
    Param p = params.get(i);
    boolean open = p.group.equals(selGroup);
    if (!p.group.equals(lastGroup)) {
      fill(255, 185, 90);
      int cnt = 0;
      for (Param q : params) if (q.group.equals(p.group)) cnt++;
      text((open ? "- " : "+ ") + p.group + (open ? "" : "  (" + cnt + ")"), x, y);
      y += lh;
      lastGroup = p.group;
    }
    if (!open) continue;
    boolean sel = (i == selIdx);
    String note = paramNote(p);
    if (note == null) fill(sel ? color(255, 230, 120) : color(215));
    else fill(sel ? color(170, 150, 90) : color(110));
    text((sel ? "> " : "  ") + String.format("%-19s", p.name) + p.show() + (note == null ? "" : "  (" + note + ")"), x, y);
    y += lh;
  }
  y += 6;
  fill(160, 210, 255);
  float mp = exportW() * (float) exportH() / 1000000.0;
  text("Blatt " + round(sheetW) + " x " + round(sheetH) + " mm   Raster " + gw + " x " + gh, x, y); y += lh;
  text("Export " + exportW() + " x " + exportH() + " px (" + String.format(Locale.US, "%.1f", mp) + " MP)", x, y); y += lh;
  String st = simRunning ? (paused ? "Pause " : (phase == 0 ? "Rücken " : "Rillen ")) + round(100.0 * simSteps / max(1, simTotal)) + " %" : "fertig";
  text("Landschaft: " + st, x, y); y += lh;
  text("Linien " + strokes.size() + "   Formen " + loopCount + "   Vorschau " + renderMs + " ms", x, y); y += lh + 4;
  fill(170);
  text("Auf/Ab wählen  Links/Rechts ändern (Shift x10)", x, y); y += lh;
  text("Tab Gruppe  1 Relief  2 Linien  3 Papercut", x, y); y += lh;
  text("R Seed  E neu  Leer Pause  H HUD", x, y); y += lh;
  text("T TIFF  P PNG  S SVG  M Höhenkarte  X alles", x, y); y += lh;
  if (millis() < msgUntil) {
    fill(140, 255, 160);
    text(msg, x, y); y += lh;
  }
  hudH = y;
}

// null = Parameter wirkt; sonst kurzer Hinweis, warum er gerade nichts bewirkt
String paramNote(Param p) {
  int m = pMode.i();
  if (p.group.equals("Relief") && m != 0) return "nur Relief";
  if (p.group.equals("Linien") && m != 1) return "nur Linien";
  if (p.group.equals("Papercut") && !(m == 2 || (m == 1 && pGround.i() == 1))) return "nur Papercut";
  return null;
}

void flash(String s) {
  msg = s;
  msgUntil = millis() + 6000;
  println(s);
}

// ---------------- Eingabe ----------------
void keyPressed() {
  if (key == CODED) {
    int n = params.size();
    if (keyCode == SHIFT) shiftDown = true;
    else if (keyCode == UP) selIdx = (selIdx - 1 + n) % n;
    else if (keyCode == DOWN) selIdx = (selIdx + 1) % n;
    else if (keyCode == LEFT) changeParam(-1);
    else if (keyCode == RIGHT) changeParam(1);
    return;
  }
  if (key == TAB) {
    String g0 = params.get(selIdx).group;
    int n = params.size(), i = selIdx;
    do { i = (i + 1) % n; } while (params.get(i).group.equals(g0) && i != selIdx);
    selIdx = i;
    return;
  }
  char c = Character.toLowerCase(key);
  if (simRunning && "tpsmx".indexOf(c) >= 0) { flash("Bitte warten, die Landschaft wird noch berechnet"); return; }
  switch (c) {
    case '1': case '2': case '3': pMode.v = c - '1'; onChange(pMode); break;
    case 'r': pSeed.v = floor(random(100000)); onChange(pSeed); break;
    case ' ': paused = !paused; break;
    case 'e': restartSim(); break;
    case 'h': showHud = !showHud; layoutPreview(); break;
    case 't': { String d = newDir(); exportTiff(d); writeParams(d); flash("TIFF: " + d); break; }
    case 'p': { String d = newDir(); exportPng(d); writeParams(d); flash("PNG: " + d); break; }
    case 's': {
      if (pMode.i() == 0) { flash("SVG gibt es für Linien (2) und Papercut (3)"); break; }
      String d = newDir(); exportSvg(d); writeParams(d); flash("SVG: " + d); break;
    }
    case 'm': { String d = newDir(); exportHeight(d); writeParams(d); flash("Höhenkarte: " + d); break; }
    case 'x': exportAll(); break;
  }
}

void keyReleased() {
  if (key == CODED && keyCode == SHIFT) shiftDown = false;
}

void changeParam(int dir) {
  Param p = params.get(selIdx);
  float st = p.step * (shiftDown ? 10 : 1);
  float nv = constrain(p.v + dir * st, p.min, p.max);
  nv = round(nv / p.step) * p.step;
  if (p.isInt) nv = round(nv);
  if (nv != p.v) {
    p.v = nv;
    onChange(p);
  }
}

void onChange(Param p) {
  if (p.level == LV_EXPORT) return;
  if (p.level == LV_FORMAT) applyFormat();
  else if (p.level == LV_SIM) restartSim();
  else if (p.level == LV_LIGHT) mapsDirty = true;
  else if (p.level == LV_LINES) { linesDirty = true; contoursDirty = true; }
  else if (p.level == LV_CONTOUR) contoursDirty = true;
  renderDirty = true;
}
