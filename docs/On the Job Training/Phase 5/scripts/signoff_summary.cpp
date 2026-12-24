// =============================================================================
// signoff_summary.cpp: one-page signoff summary of a run (Phase 4 tool, reused in Phase 5)
// -----------------------------------------------------------------------------
// Build once:   g++ -std=c++17 -O2 -o scripts/signoff_summary scripts/signoff_summary.cpp
// Use:          ./scripts/signoff_summary              (latest run in runs/)
//               ./scripts/signoff_summary runs/<run>   (a specific run)
//
// Reads runs/<run>/final/metrics.json and prints PASS/FAIL for every target.
// Patch 15 (Rev 3.1, the P5 criteria, decided before run_r33):
//   Graded, at ALL 9 corners (P5 Lab Manual: "every corner PASS"):
//     setup and hold worst slack and TNS, max slew, cap and fanout violations,
//     DRC, LVS, antenna, and setup and hold slack with a 5 % timing derate
//     from reports/derate_<run>.txt (scripts/run_sta_derate.sh, tool shell).
//     The derate report must be newer than metrics.json and its columns
//     without derate must match metrics.json, otherwise INCOMPLETE.
//   Information only (reports/skew_<run>_<tt|ss|ff>.txt, run_clock_skew.sh):
//     flip-flop to flip-flop skew (global and local), the clock gating check
//     slack (already part of the setup and hold rows), and the worst pair of
//     skew.max.rpt. The skew target 0.100 ns comes from P4 (5 ns clock, tt
//     corners, P4 Lab Guide Part N) and is not defined for P5, so it is
//     printed next to the measured skew but not graded.
// Until patch 14 the timing rows were graded at the tt corners only, the
// default of LibreLane (TIMING_VIOLATION_CORNERS "*tt*") and of P4.
// Standard library only (C++17). metrics.json is a flat {"key": value} object.
// =============================================================================
#include <cmath>
#include <cstdlib>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <functional>
#include <iostream>
#include <map>
#include <sstream>
#include <string>
#include <vector>

namespace fs = std::filesystem;

namespace {

// Minimal reader for a flat JSON object: keys are strings, values are
// numbers, strings, true/false/null. Nested objects/arrays are kept as raw text.
std::map<std::string, std::string> read_flat_json(const std::string& path) {
    std::ifstream f(path);
    std::stringstream ss;
    ss << f.rdbuf();
    const std::string s = ss.str();
    std::map<std::string, std::string> out;
    size_t i = s.find('{');
    if (i == std::string::npos) return out;
    ++i;
    auto skip_ws = [&]() { while (i < s.size() && std::isspace(static_cast<unsigned char>(s[i]))) ++i; };
    auto read_string = [&]() {
        std::string r;
        ++i;  // opening quote
        while (i < s.size() && s[i] != '"') {
            if (s[i] == '\\' && i + 1 < s.size()) { r += s[i + 1]; i += 2; }
            else r += s[i++];
        }
        ++i;  // closing quote
        return r;
    };
    while (i < s.size()) {
        skip_ws();
        if (i >= s.size() || s[i] == '}') break;
        if (s[i] == ',') { ++i; continue; }
        if (s[i] != '"') { ++i; continue; }
        std::string key = read_string();
        skip_ws();
        if (i < s.size() && s[i] == ':') ++i;
        skip_ws();
        std::string val;
        if (i < s.size() && s[i] == '"') {
            val = read_string();
        } else if (i < s.size() && (s[i] == '{' || s[i] == '[')) {
            int depth = 0;
            size_t start = i;
            do {
                if (s[i] == '{' || s[i] == '[') ++depth;
                else if (s[i] == '}' || s[i] == ']') --depth;
                ++i;
            } while (i < s.size() && depth > 0);
            val = s.substr(start, i - start);
        } else {
            size_t start = i;
            while (i < s.size() && s[i] != ',' && s[i] != '}') ++i;
            val = s.substr(start, i - start);
            while (!val.empty() && std::isspace(static_cast<unsigned char>(val.back()))) val.pop_back();
        }
        out[key] = val;
    }
    return out;
}

bool to_number(const std::string& v, double& d) {
    if (v.empty() || v == "null" || v == "true" || v == "false") return false;
    try {
        size_t pos = 0;
        d = std::stod(v, &pos);
        return pos == v.size();
    } catch (...) {
        return false;
    }
}

// Worst value of a metric over all corners whose name contains 'corner_tag'
// (e.g. "tt"). worst_is_min: true for slack/TNS, false for |skew|.
bool corner_worst(const std::map<std::string, std::string>& m, const std::string& key,
                  const std::string& corner_tag, bool worst_is_min, double& out) {
    const std::string prefix = key + "__corner:";
    bool found = false;
    for (const auto& [k, v] : m) {
        if (k.compare(0, prefix.size(), prefix) != 0) continue;
        if (k.find(corner_tag, prefix.size()) == std::string::npos) continue;
        double d;
        if (!to_number(v, d)) continue;
        if (!worst_is_min) d = std::fabs(d);
        if (!found || (worst_is_min ? d < out : d > out)) out = d;
        found = true;
    }
    return found;
}

// Real clock skew (|source latency - target latency|, without clock
// uncertainty) from <run>/NN-openroad-stapostpnr/<corner>/skew.max.rpt,
// worst over the corners whose name contains 'corner_tag'.
// Understands both report styles:
//   new:  "  0.51 source latency X"  /  " -0.46 target latency Y"
//   old:  a "Latency CRPR Skew" table whose last line ends with the skew
bool real_skew_from_reports(const fs::path& run, const std::string& corner_tag, double& out,
                            std::string* pair = nullptr) {
    // pick the last post-route STA step (highest step number)
    fs::path sta_dir;
    int best_num = -1;
    if (!fs::is_directory(run)) return false;
    for (const auto& e : fs::directory_iterator(run)) {
        const std::string name = e.path().filename().string();
        if (!e.is_directory() || name.find("stapostpnr") == std::string::npos) continue;
        int num = std::atoi(name.c_str());
        if (num > best_num) { best_num = num; sta_dir = e.path(); }
    }
    if (sta_dir.empty()) return false;

    bool found = false;
    for (const auto& c : fs::directory_iterator(sta_dir)) {
        if (!c.is_directory()) continue;
        if (c.path().filename().string().find(corner_tag) == std::string::npos) continue;
        std::ifstream f(c.path() / "skew.max.rpt");
        if (!f) continue;
        std::string line;
        double src = 0, tgt = 0, table_skew = 0;
        bool have_src = false, have_tgt = false, have_table = false, in_table = false;
        std::string src_pin, tgt_pin;
        std::vector<std::string> table_pins;
        // the pin name follows the word "latency" (new style) or stands alone
        // on a line that ends with ^ or v (old style table)
        auto pin_after = [](const std::string& l) {
            std::istringstream s(l.substr(l.find("latency") + 7));
            std::string n;
            s >> n;
            return n;
        };
        while (std::getline(f, line)) {
            std::istringstream ls(line);
            double v;
            std::string w1, w2;
            if (line.find("source latency") != std::string::npos && (ls >> v)) { src = v; have_src = true; src_pin = pin_after(line); }
            else if (line.find("target latency") != std::string::npos && (ls >> v)) { tgt = v; have_tgt = true; tgt_pin = pin_after(line); }
            else if (line.find("Latency") != std::string::npos && line.find("Skew") != std::string::npos) in_table = true;
            else if (in_table) {
                double a, b, cval;
                std::istringstream ts(line);
                if (ts >> a >> b >> cval) { table_skew = cval; have_table = true; }
                else if (line.find('/') != std::string::npos) {
                    std::istringstream ns(line);
                    std::string n;
                    if (ns >> n) table_pins.push_back(n);
                }
            }
        }
        double skew;
        std::string names;
        if (have_src && have_tgt) {
            skew = std::fabs(src + tgt);   // target is printed negative
            names = src_pin + " -> " + tgt_pin;
        } else if (have_table) {
            skew = std::fabs(table_skew);
            if (table_pins.size() >= 2) names = table_pins[0] + " -> " + table_pins[1];
        } else {
            continue;
        }
        if (!found || skew > out) {
            out = skew;
            if (pair) *pair = names;
        }
        found = true;
    }
    return found;
}

// Rev 3.1: values from reports/skew_<run>_<corner>.txt (run_clock_skew.sh).
// Worst flip-flop skew and worst gating check slack over the RC corners in it.
// Returns 0 = no report, 1 = report older than metrics.json, 2 = read.
struct SkewReport {
    double ff_skew = 0;
    bool have_ff = false;
    double local_skew = 0;
    bool have_local = false;
    double gate_setup = 0, gate_hold = 0;
    bool have_gate = false;
};

int read_skew_report(const fs::path& run, const std::string& corner,
                     const fs::path& metrics, SkewReport& r) {
    const fs::path rep = fs::path("reports") /
                         ("skew_" + run.filename().string() + "_" + corner + ".txt");
    if (!fs::is_regular_file(rep)) return 0;
    if (fs::last_write_time(rep) < fs::last_write_time(metrics)) return 1;
    std::ifstream f(rep);
    std::string line;
    while (std::getline(f, line)) {
        if (line.rfind("Flip-flop to flip-flop skew", 0) == 0) {
            // one line per RC corner (nom, min, max SPEF): keep the worst
            const auto pos = line.find(':');
            double v = 0;
            std::istringstream vs(pos == std::string::npos ? std::string() : line.substr(pos + 1));
            if (vs >> v) {
                if (!r.have_ff || v > r.ff_skew) r.ff_skew = v;
                r.have_ff = true;
            }
        } else if (line.rfind("Local skew", 0) == 0) {
            const auto pos = line.find("|skew|");
            double v = 0;
            std::istringstream vs(pos == std::string::npos ? std::string() : line.substr(pos + 6));
            if (vs >> v) {
                if (!r.have_local || v > r.local_skew) r.local_skew = v;
                r.have_local = true;
            }
        } else if (line.rfind("ICG gating check", 0) == 0) {
            double s = 0, h = 0;
            const auto ps = line.find("setup slack");
            const auto ph = line.find("hold slack");
            if (ps == std::string::npos || ph == std::string::npos) continue;
            std::istringstream ss(line.substr(ps + 11)), hs(line.substr(ph + 10));
            if ((ss >> s) && (hs >> h)) {
                if (!r.have_gate || s < r.gate_setup) r.gate_setup = s;
                if (!r.have_gate || h < r.gate_hold) r.gate_hold = h;
                r.have_gate = true;
            }
        }
    }
    return 2;
}

// Rev 3.1: worst count of a per-corner metric over ALL corners.
bool all_corner_max(const std::map<std::string, std::string>& m, const std::string& key, double& out) {
    const std::string prefix = key + "__corner:";
    bool found = false;
    for (const auto& [k, v] : m) {
        if (k.rfind(prefix, 0) != 0) continue;
        double d;
        if (!to_number(v, d)) continue;
        if (!found || d > out) out = d;
        found = true;
    }
    if (!found) {
        auto it = m.find(key);
        found = (it != m.end()) && to_number(it->second, out);
    }
    return found;
}

fs::path latest_run() {
    if (!fs::is_directory("runs")) {
        std::cerr << "No runs/ folder found. Run the flow first.\n";
        std::exit(1);
    }
    fs::path best;
    fs::file_time_type best_t{};
    for (const auto& e : fs::directory_iterator("runs")) {
        if (!e.is_directory()) continue;
        auto t = fs::last_write_time(e);
        if (best.empty() || t > best_t) { best = e.path(); best_t = t; }
    }
    if (best.empty()) { std::cerr << "runs/ is empty. Run the flow first.\n"; std::exit(1); }
    return best;
}

// Patch 15: worst value of a per corner metric over ALL corners, with the
// corner name. worst_is_min: true for slack and TNS.
bool worst_named(const std::map<std::string, std::string>& m, const std::string& key,
                 bool worst_is_min, double& out, std::string& corner) {
    const std::string prefix = key + "__corner:";
    bool found = false;
    for (const auto& [k, v] : m) {
        if (k.rfind(prefix, 0) != 0) continue;
        double d;
        if (!to_number(v, d)) continue;
        if (!found || (worst_is_min ? d < out : d > out)) { out = d; corner = k.substr(prefix.size()); }
        found = true;
    }
    return found;
}

// Patch 15: reports/derate_<run>.txt (run_sta_derate.sh). One line per
// corner: name, setup, setup derated, setup derated TNS, hold, hold derated,
// hold derated TNS. Returns 0 = no report, 1 = older than metrics.json,
// 2 = read.
struct DerateRow { std::string corner; double s0, s1, st1, h0, h1, ht1; };
int read_derate(const fs::path& run, const fs::path& metrics, std::vector<DerateRow>& rows, int& pct) {
    const fs::path rep = fs::path("reports") / ("derate_" + run.filename().string() + ".txt");
    if (!fs::is_regular_file(rep)) return 0;
    if (fs::last_write_time(rep) < fs::last_write_time(metrics)) return 1;
    std::ifstream f(rep);
    std::string line;
    pct = 0;
    while (std::getline(f, line)) {
        if (line.rfind("Setup and hold slack with a ", 0) == 0) {
            std::istringstream ps(line.substr(28));
            ps >> pct;
            continue;
        }
        std::istringstream ls(line);
        DerateRow r;
        if (ls >> r.corner >> r.s0 >> r.s1 >> r.st1 >> r.h0 >> r.h1 >> r.ht1) rows.push_back(r);
    }
    return 2;
}


}  // namespace

int main(int argc, char** argv) {
    const fs::path run = (argc > 1) ? fs::path(argv[1]) : latest_run();
    const fs::path metrics = run / "final" / "metrics.json";
    if (!fs::is_regular_file(metrics)) {
        std::cerr << metrics.string() << " not found - did the flow finish?\n";
        return 1;
    }
    const auto m = read_flat_json(metrics.string());
    const std::string line(70, '-');
    bool all_ok = true, incomplete = false;

    auto row = [&](const std::string& label, double v, std::string where, const char* target, bool ok) {
        all_ok = all_ok && ok;
        if (std::string(target).rfind("=", 0) == 0 && v == 0) where = "";   // a zero count or TNS: no worst corner
        std::printf("%-34s %8.3f %-17s %-6s %s\n", label.c_str(), v, where.c_str(), target, ok ? "PASS" : "FAIL");
    };
    auto missing = [&](const std::string& label, const char* target, const char* why) {
        incomplete = true;
        std::printf("%-34s %8s %-17s %-6s %s\n", label.c_str(), "n/a", "", target, why);
    };

    std::printf("\nSignoff summary for %s  (P5 criteria: all 9 corners, patch 18)\n", run.string().c_str());
    if (argc > 2) std::printf("(corner argument '%s' ignored: every corner is graded)\n", argv[2]);
    std::printf("%s\n%-34s %8s %-17s %-6s %s\n%s\n", line.c_str(), "check", "value", "worst corner", "target", "", line.c_str());

    // ---- timing at all corners, as the flow measured it ----
    struct T { const char* label; const char* key; bool tns; };
    const T timing[] = {
        {"Setup worst slack (ns)", "timing__setup__ws", false},
        {"Setup TNS (ns)", "timing__setup__tns", true},
        {"Hold worst slack (ns)", "timing__hold__ws", false},
        {"Hold TNS (ns)", "timing__hold__tns", true},
    };
    for (const auto& c : timing) {
        double v = 0;
        std::string cn;
        if (worst_named(m, c.key, true, v, cn))
            row(c.label, v, cn, c.tns ? "= 0" : ">= 0", c.tns ? v == 0 : v >= 0);
        else
            missing(c.label, c.tns ? "= 0" : ">= 0", "MISSING");
    }

    // ---- timing with a flat derate (run_sta_derate.sh) ----
    std::vector<DerateRow> dr;
    int pct = 0;
    const int dst = read_derate(run, metrics, dr, pct);
    if (dst == 2 && dr.size() == 9) {
        // the columns without derate must equal metrics.json (same STA setup as the flow)
        int match = 0;
        for (const auto& r : dr) {
            double ms = 0, mh = 0;
            auto is = m.find("timing__setup__ws__corner:" + r.corner);
            auto ih = m.find("timing__hold__ws__corner:" + r.corner);
            if (is != m.end() && ih != m.end() && to_number(is->second, ms) && to_number(ih->second, mh) &&
                std::fabs(ms - r.s0) <= 0.005 && std::fabs(mh - r.h0) <= 0.005)
                ++match;
        }
        const std::string ls = "Setup slack, " + std::to_string(pct) + " % derate (ns)";
        const std::string lh = "Hold slack, " + std::to_string(pct) + " % derate (ns)";
        if (match != 9) {
            std::printf("derate report: only %d of 9 corners match metrics.json without derate\n", match);
            missing(ls, ">= 0", "MISMATCH");
            missing(lh, ">= 0", "MISMATCH");
        } else {
            const DerateRow* ws = &dr[0];
            const DerateRow* wh = &dr[0];
            for (const auto& r : dr) {
                if (r.s1 < ws->s1) ws = &r;
                if (r.h1 < wh->h1) wh = &r;
            }
            row(ls, ws->s1, ws->corner, ">= 0", ws->s1 >= 0);
            row(lh, wh->h1, wh->corner, ">= 0", wh->h1 >= 0);
        }
    } else {
        const char* why = dst == 0 ? "MISSING" : (dst == 1 ? "OLD REPORT" : "NOT 9 CORNERS");
        missing("Setup slack, derate (ns)", ">= 0", why);
        missing("Hold slack, derate (ns)", ">= 0", why);
    }

    // ---- electrical and physical rules ----
    double v = 0;
    std::string cn;
    if (worst_named(m, "design__max_slew_violation__count", false, v, cn) || all_corner_max(m, "design__max_slew_violation__count", v))
        row("Max slew violations", v, cn, "= 0", v == 0);
    else
        missing("Max slew violations", "= 0", "MISSING");
    cn.clear();
    if (worst_named(m, "design__max_cap_violation__count", false, v, cn) || all_corner_max(m, "design__max_cap_violation__count", v))
        row("Max cap violations", v, cn, "= 0", v == 0);
    else
        missing("Max cap violations", "= 0", "MISSING");
    // patch 18: the course SDC rule set_max_fanout 10 (P5 Lab Manual, Part L,
    // "6. Design rules"), every gate including clock buffers; details per net
    // with scripts/fanout_check.py
    cn.clear();
    if (worst_named(m, "design__max_fanout_violation__count", false, v, cn) ||
        all_corner_max(m, "design__max_fanout_violation__count", v))
        row("Max fanout violations (SDC 10)", v, "", "= 0", v == 0);
    else
        missing("Max fanout violations (SDC 10)", "= 0", "MISSING");
    const std::pair<const char*, const char*> single[] = {
        {"Routing DRC errors", "route__drc_errors"},
        {"Magic DRC errors", "magic__drc_error__count"},
        {"KLayout DRC errors", "klayout__drc_error__count"},
        {"LVS errors", "design__lvs_error__count"},
        {"Antenna violating nets", "antenna__violating__nets"},
    };
    for (const auto& [label, key] : single) {
        auto it = m.find(key);
        if (it != m.end() && to_number(it->second, v)) row(label, v, "", "= 0", v == 0);
        else missing(label, "= 0", "MISSING");
    }

    // ---- information ----
    std::printf("%s\nFor information (not graded):\n", line.c_str());
    for (const char* g : {"tt", "ss", "ff"}) {
        double s = 0, h = 0;
        if (corner_worst(m, "timing__setup__ws", g, true, s) && corner_worst(m, "timing__hold__ws", g, true, h))
            std::printf("  '%s' corners: setup WNS %.3f ns, hold WNS %.3f ns\n", g, s, h);
    }
    bool any_gate = false;
    double gs = 0, gh = 0;
    for (const char* g : {"tt", "ss", "ff"}) {
        SkewReport sr;
        const int st = read_skew_report(run, g, metrics, sr);
        if (st == 0) {
            std::printf("  clock skew '%s': no report (bash scripts/run_clock_skew.sh %s %s)\n", g, run.string().c_str(), g);
            continue;
        }
        if (st == 1) {
            std::printf("  clock skew '%s': report older than this run, run run_clock_skew.sh again\n", g);
            continue;
        }
        std::printf("  clock skew '%s': flip-flop to flip-flop", g);
        if (sr.have_ff) std::printf(" %.3f ns", sr.ff_skew); else std::printf(" n/a");
        if (sr.have_local) std::printf(", local %.3f ns", sr.local_skew);
        std::printf("%s\n", std::string(g) == "tt" ? "  (P4 target 0.100 ns at tt, not defined for P5)" : "");
        if (sr.have_gate) {
            if (!any_gate || sr.gate_setup < gs) gs = sr.gate_setup;
            if (!any_gate || sr.gate_hold < gh) gh = sr.gate_hold;
            any_gate = true;
        }
    }
    if (any_gate)
        std::printf("  ICG clock gating check: setup slack %.3f ns, hold slack %.3f ns (inside the setup and hold rows)\n", gs, gh);
    double pair = 0;
    std::string pair_pins;
    if (real_skew_from_reports(run, "tt", pair, &pair_pins))
        std::printf("  skew.max.rpt worst pair of any check, tt: %.3f ns, %s\n", pair, pair_pins.c_str());
    std::printf("%s\n", line.c_str());
    const std::pair<const char*, const char*> info[] = {
        {"Instances", "design__instance__count"},
        {"Core area (um^2)", "design__core__area"},
        {"Utilization", "design__instance__utilization"},
        {"Die box (um)", "design__die__bbox"},
    };
    for (const auto& [label, key] : info) {
        auto it = m.find(key);
        std::printf("%-34s %s\n", label, it == m.end() ? "n/a" : it->second.c_str());
    }
    std::printf("%s\n", line.c_str());
    if (!all_ok)
        std::printf("SIGNOFF: NOT CLEAN - fix the FAIL lines\n");
    else if (incomplete)
        std::printf("SIGNOFF: INCOMPLETE, run 'bash scripts/run_sta_derate.sh %s' in the LibreLane tool shell\n",
                    run.string().c_str());
    else
        std::printf("SIGNOFF: ALL TARGETS MET (all 9 corners, with %d %% derate)\n", pct);

    const fs::path gds_dir = run / "final" / "gds";
    if (fs::is_directory(gds_dir)) {
        for (const auto& e : fs::directory_iterator(gds_dir)) {
            if (e.path().extension() == ".gds") {
                std::printf("GDSII: %s\n", e.path().string().c_str());
                break;
            }
        }
    }
    return !all_ok ? 2 : (incomplete ? 3 : 0);
}
