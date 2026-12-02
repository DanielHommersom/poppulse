"""Levels 31-300 for Stage Mode (levels 1-30 in stages.json are kept as they are,
so players keep the stars they earned on them).

  python3 tools/gen_levels_300.py            # generate, balance with the bot, write
  python3 tools/gen_levels_300.py --verify   # only play the written levels

Twelve worlds of 25 levels. Every world from 2 on has its own signature; every
5th level is a peak and the level after it is calmer. tools/level_bot.tscn plays
each level with a casual and a skilled player; a level that is too hard is eased
and played again. Time limits and stars follow from the measured times, with the
same formulas as docs/levels.md. Deterministic except for the bot's own luck.
"""
import json, os, random, subprocess, sys, tempfile
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT = os.path.join(ROOT, "data", "stages", "stages.json")
GODOT = os.environ.get("GODOT") or next((p for p in (
    os.path.expanduser("~/Downloads/Godot.app/Contents/MacOS/Godot"),
    "/Applications/Godot.app/Contents/MacOS/Godot") if os.path.exists(p)), "godot")
RUNS = 20
JOBS = 8
WORLDS = ["First Light", "Neon Nights", "Pair Parade", "Fast Fade", "Trap Garden", "Pattern Path",
          "Triple Time", "Big Board", "Pulse Waves", "Steel Nerves", "Marathon", "Grand Pulse"]


# --- patterns: lists of groups of bubble indices on a c x r board ------------------
def ring(c, r):
    p = [(x, 0) for x in range(c)] + [(c-1, y) for y in range(1, r)]
    p += [(x, r-1) for x in range(c-2, -1, -1)] + [(0, y) for y in range(r-2, 0, -1)]
    return [[y*c+x] for x, y in p]
def spiral(c, r):
    seen, out, x, y, dx, dy = set(), [], 0, 0, 1, 0
    for _ in range(c*r):
        out.append([y*c+x]); seen.add((x, y))
        nx, ny = x+dx, y+dy
        if not (0 <= nx < c and 0 <= ny < r) or (nx, ny) in seen:
            dx, dy = -dy, dx
            nx, ny = x+dx, y+dy
        x, y = nx, ny
    return out
def snake(c, r): return [[y*c+(x if y % 2 == 0 else c-1-x)] for y in range(r) for x in range(c)]
def columns(c, r): return [[(y if x % 2 == 0 else r-1-y)*c+x] for x in range(c) for y in range(r)]
def mirror(c, r): return [[y*c+x, y*c+c-1-x] for y in range(r) for x in range(c//2)]
def opposite(c, r): return [[i, c*r-1-i] for i in range(c*r//2)]
def cross(c, r): return [[y*c+c//2] for y in range(r)] + [[(r//2)*c+x] for x in range(c) if x != c//2]
def diagonals(c, r):
    n = min(c, r)
    return [[i*c+i, i*c+c-1-i] if i != c-1-i else [i*c+i] for i in range(n)]
def checker(c, r):
    a = [y*c+x for y in range(r) for x in range(c) if (x+y) % 2 == 0]
    b = [y*c+x for y in range(r) for x in range(c) if (x+y) % 2]
    return [[i] for i in a+b[::-1]]
def rain(c, r): return [[y*c+(x*3+y) % c] for x in range(c) for y in range(r)]
def corners(c, r): return [[0, c*r-1], [c-1, c*(r-1)], [c//2, c*(r-1)+c//2], [(r//2)*c, (r//2)*c+c-1]]
PATTERNS = {"ring": ring, "spiral": spiral, "snake": snake, "columns": columns, "mirror pairs": mirror,
            "opposites": opposite, "cross": cross, "diagonals": diagonals, "checkerboard": checker,
            "rain": rain, "corners": corners}


def build(i):
    """One level, before balancing."""
    rnd = random.Random(9000+i)
    w = (i-1)//25               # 0-based world
    k = (i-1) % 25              # place in the world
    slot = k % 5                # 4 = peak, 0 = breather
    peak = slot == 4
    g = (i-31)/269.0            # 0..1 over all new levels
    h = min(1.0, max(0.0, 0.62*g + 0.30*(k/24.0) + (0.16 if peak else -0.10 if slot == 0 else 0.03*slot)))
    board = rnd.choice([[4, 5], [5, 5], [5, 6], [4, 6]])
    sim, dec, pat, mm, curve = 1, 0.0, None, 5 if slot == 0 else 4 if not peak else 3, "linear"
    goal, act, lifem = 26+16*h+5*peak, 2 if h < .3 else 3, 1.0
    names = list(PATTERNS)
    rnd.shuffle(names)
    if w in (1, 11):            # a bit of everything
        feat = ["steady", "pairs", "decoys", "pattern", "mix"][slot] if w == 1 else ["pattern", "waves", "triples", "decoys", "mix"][slot]
    else:
        feat = {2: "pairs", 3: "fast", 4: "decoys", 5: "pattern", 6: "triples", 7: "big", 8: "waves", 9: "nerves", 10: "marathon"}[w]
    if feat in ("pairs", "mix") or (feat in ("fast", "big", "marathon", "waves", "nerves") and k % 3 == 1):
        sim = 2; act = max(act, 2+(h > .5))
    if feat == "pairs" and k % 4 == 3: pat = rnd.choice(["mirror pairs", "opposites", "diagonals", "corners"])
    if feat == "fast":
        board = rnd.choice([[3, 4], [4, 4], [3, 5], [4, 5]]); lifem = .88; goal *= .95
    if feat in ("decoys", "mix"): dec = .12+.16*h
    if feat == "decoys" and k % 5 in (2, 3): sim = 2
    if feat == "decoys" and k % 6 == 5: pat = names[0]
    if feat == "pattern":
        pat = list(PATTERNS)[(k+w) % len(PATTERNS)] if w != 1 else names[0]
        if k % 4 == 2: dec = .1+.1*h
    if feat == "triples": sim = 3; act = 3+(h > .6 or peak)
    if feat == "big": board = rnd.choice([[6, 6], [5, 7], [6, 7], [5, 8], [6, 8]]); lifem = 1.12; dec = .12 if k % 4 == 3 else 0
    if feat == "waves": curve = "waves"
    if feat == "nerves": mm = 1 if peak else 2; goal *= .82; lifem = 1.08
    if feat == "marathon": goal = 52+26*(k/24.0)+6*peak; mm = 6 if not peak else 5; lifem = 1.05
    if feat == "mix": pat = names[0] if k % 2 else None
    goal = int(round(goal+rnd.randint(-2, 2)))
    per = 1+.22*(sim-1)
    si0, si1 = (.86-.26*h)*per, (.70-.24*h)*per
    lt0, lt1 = (1.62-.62*h)*lifem+.1*(sim-1), (1.34-.56*h)*lifem+.1*(sim-1)
    j = rnd.uniform(.97, 1.03)
    l = {"id": i, "name": "%s %d" % (WORLDS[w], k+1), "element": feat+(" · "+pat if pat else ""), "board": board,
         "goal": goal, "max_mistakes": mm, "_feat": feat, "_peak": peak, "_h": h,
         "_si": [si0*j, si1*j], "_lt": [lt0*j, lt1*j], "_act": [max(sim, act-1), act], "_sim": sim, "_dec": dec,
         "_pat": PATTERNS[pat](*board) if pat else None, "_curve": curve}
    return l


def emit(l):
    xe = max(6, int(round(l["goal"]*.5)))
    si, lt = l["_si"], [max(x, .60) for x in l["_lt"]]
    if l["_curve"] == "waves":  # calm - burst - calm - burst: both breathe with the pulse
        n = 4; step = round(xe/n, 1)
        sik = [[round(step*a, 1), round(si[0]*1.15 if a % 2 == 0 else si[1]*.82, 2)] for a in range(n+3)]
        ltk = [[round(step*a, 1), round(lt[0] if a % 2 == 0 else lt[1], 2)] for a in range(n+3)]
        p = {"spawn_interval": {"keys": sik}, "lifetime": {"keys": ltk}}
    else:
        p = {"spawn_interval": [round(x, 2) for x in si], "lifetime": [round(x, 2) for x in lt]}
    p["max_active"] = l["_act"]; p["simultaneous_targets"] = l["_sim"]
    o = {k: l[k] for k in ("id", "name", "element", "board", "goal")}
    o["time_limit"] = l.get("time_limit", 150); o["max_mistakes"] = l["max_mistakes"]
    o["difficulty"] = {"axis": "time", "x_start": 0, "x_end": xe, "easing": "linear", "params": p}
    if l["_dec"]: o["decoy_chance"] = round(l["_dec"], 2)
    if l["_pat"]: o["pattern"] = l["_pat"]; o["pattern_loop"] = True
    o["stars"] = l.get("stars", {"3": {"time": 0, "mistakes": 0}, "2": {"time": 0, "mistakes": 0}})
    return o


def write(defaults, levels):
    worlds = [{"name": n, "from": 25*a+1, "to": 25*a+25} for a, n in enumerate(WORLDS)]
    s = '{\n  "defaults": '+json.dumps(defaults)+',\n  "worlds": '+json.dumps(worlds)+',\n  "levels": [\n'
    s += ',\n'.join('    '+json.dumps(l, ensure_ascii=False) for l in levels)+'\n  ]\n}\n'
    open(OUT, "w").write(s)


def play(ids):
    """Bot results: {profile: {id: [runs]}}, several headless games side by side."""
    tmp = tempfile.mkdtemp()
    chunks = [c for c in (ids[a::JOBS] for a in range(JOBS)) if c]
    ps = []
    for n, c in enumerate(chunks):
        f = os.path.join(tmp, "%d.json" % n)
        ps.append((f, subprocess.Popen([GODOT, "--headless", "--fixed-fps", "60", "--path", ROOT, "res://tools/level_bot.tscn", "--",
                   "--test-save", "--runs=%d" % RUNS, "--ids="+",".join(map(str, c)), "--out="+f], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)))
    rep = {"casual": {}, "skilled": {}}
    for f, p in ps:
        p.wait()
        d = json.load(open(f))
        for k in rep: rep[k].update(d[k])
    return rep


def med(xs): return sorted(xs)[len(xs)//2]
def wins(rs): return sum(1 for r in rs if r["won"])
def target(l):
    """Casual win rate to aim for: high at 31, lower towards 300, dips on peaks."""
    g = (l["id"]-31)/269.0
    return (.90-.38*g) if l["_peak"] else (.98-.14*g) if (l["id"]-1) % 5 == 0 else (.95-.24*g)


def main():
    src = json.load(open(OUT))
    first30 = [l for l in src["levels"] if l["id"] <= 30]
    if "--verify" in sys.argv:
        rep = play(list(range(1, 301)))
        json.dump(rep, open(os.path.join(ROOT, "_capture", "level_bot_300.json"), "w"))
        return report(rep)
    new = {i: build(i) for i in range(31, 301)}
    todo, rep = sorted(new), {"casual": {}, "skilled": {}}
    for rnd in range(22):
        write(src["defaults"], first30+[emit(new[i]) for i in sorted(new)])
        r = play(todo)
        for k in rep: rep[k].update(r[k])
        off, step = [], max(.015, .07*.88**rnd)
        for i in todo:
            l = new[i]
            c, k, t = wins(rep["casual"][str(i)])/RUNS, wins(rep["skilled"][str(i)])/RUNS, target(l)
            if k < .85 or c < t-.10: f = 1+step
            elif c > t+.07 and k >= .95 and l["_lt"][1] > .62: f = 1-step
            else: continue
            l["_lt"] = [x*f for x in l["_lt"]]; l["_si"] = [x*(1+(f-1)*.5) for x in l["_si"]]
            off.append(i)
        print("round", rnd, "played", len(todo), "adjusted", len(off), flush=True)
        todo = off
        if not off: break
    # Anything still moving: make sure its final version was measured, and never too hard.
    for _ in range(8):
        write(src["defaults"], first30+[emit(new[i]) for i in sorted(new)])
        if not todo: break
        r = play(todo)
        for k in rep: rep[k].update(r[k])
        todo = [i for i in todo if wins(rep["skilled"][str(i)]) < .85*RUNS or wins(rep["casual"][str(i)]) < (target(new[i])-.15)*RUNS]
        for i in todo:
            new[i]["_lt"] = [x*1.03 for x in new[i]["_lt"]]; new[i]["_si"] = [x*1.015 for x in new[i]["_si"]]
    for i, l in new.items():
        c = [r["time"] for r in rep["casual"][str(i)] if r["won"]] or [r["time"] for r in rep["skilled"][str(i)] if r["won"]]
        s = [r["time"] for r in rep["skilled"][str(i)] if r["won"]]
        mm = l["max_mistakes"]
        t3 = round(med(s)*1.12+.5, 1); t2 = round(max(med(c)*1.1+1, t3+.4), 1)
        l["time_limit"] = int(round(max(med(c)*1.45+2, t2+2)))
        l["stars"] = {"3": {"time": t3, "mistakes": 1 if mm >= 4 else 0}, "2": {"time": t2, "mistakes": max(mm-2, 1)}}
    write(src["defaults"], first30+[emit(new[i]) for i in sorted(new)])
    print("unresolved:", todo)


def report(rep):
    for a in range(12):
        ids = [str(i) for i in range(25*a+1, 25*a+26)]
        f = lambda p: 100*sum(wins(rep[p][i]) for i in ids)/(25*RUNS)
        three = 100*sum(r["stars"] == 3 for i in ids for r in rep["skilled"][i])/(25*RUNS)
        print("%-13s casual wins %3.0f%%  skilled wins %3.0f%%  skilled 3 stars %3.0f%%" % (WORLDS[a], f("casual"), f("skilled"), three))
    print("never won by skilled:", [i for i in rep["skilled"] if wins(rep["skilled"][i]) == 0], " skilled < 70%:", [i for i in rep["skilled"] if wins(rep["skilled"][i]) < .7*RUNS])
    print("never won by casual:", [i for i in rep["casual"] if wins(rep["casual"][i]) == 0])


main()
