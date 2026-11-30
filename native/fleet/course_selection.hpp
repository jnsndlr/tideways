#pragma once
#include <array>
#include <vector>

namespace helm {
constexpr double pi = 3.14159265358979323846;
constexpr double tau = 2 * pi;
constexpr double offsets[] = {0,    .14, -.14, .28, -.28, .45,
                              -.45, .65, -.65, .9,  -.9};
struct Course {
  double yaw, fee, offset;
};
struct Pose {
  Vec stern, bow, heading;
};
struct Threat {
  double keep, ahead, radius, bound;
  bool yield, moored, ferry;
  Vec center;
  std::vector<Pose> samples;
};
struct Chart {
  const float *height;
  const uint8_t *water;
  int n, cells;
  double half, spacing, extent, cell_size;
  int cell(float p) const {
    return std::clamp(int(std::floor((p + extent) / cell_size)), 0, cells - 1);
  }
  bool height_at(Vec p, double &result) const {
    double x = (p.x + half) / spacing, z = (p.y + half) / spacing;
    if (x < 0 || z < 0 || x >= n || z >= n)
      return false;
    int i = int(x), j = int(z);
    x -= i;
    z -= j;
    auto h = height + j * (n + 1) + i;
    double a = h[0], b = h[1], c = h[n + 1], d = h[n + 2];
    if ((i + j) % 2 == 0)
      result = x >= z ? a + (b - a) * x + (d - b) * z
                      : a + (c - a) * z + (d - c) * x;
    else
      result = x + z <= 1 ? a + (b - a) * x + (c - a) * z
                          : d + (c - d) * (1 - x) + (b - d) * (1 - z);
    return true;
  }
};
static double angle(double from, double to) {
  double d = std::fmod(to - from, tau);
  return std::fmod(2 * d, tau) - d;
}
static Vec direction(double a) {
  return {float(std::sin(a)), float(std::cos(a))};
}
static double polar(double a) {
  constexpr double curve[][2] = {{.7, .55}, {.8, .7},    {1.05, .88},
                                 {1.57, 1}, {2.3, 1.02}, {2.7, .92},
                                 {pi, .78}};
  a = std::abs(a);
  if (a < .7)
    return .12 * a / .7;
  for (int i = 1; i < 7; ++i)
    if (a <= curve[i][0]) {
      auto u = curve[i - 1], v = curve[i];
      return u[1] + (v[1] - u[1]) * ((a - u[0]) / (v[0] - u[0]));
    }
  return curve[6][1];
}
struct Boat {
  Vec center;
  double yaw, last, slow, radius, turn, speed_scale, wind, lead, shoal;
  bool sailing;
  double speed(double h) const {
    return sailing ? speed_scale * polar(angle(wind, h)) : speed_scale;
  }
};
static double land(const Boat &b, double yaw, double speed, const Chart &chart,
                   bool &valid) {
  Vec forward = direction(yaw);
  double look = 30 + std::max(speed, 3.) * 7;
  int x = chart.cell(b.center.x), y = chart.cell(b.center.y);
  for (double s = 6; s <= look; s += 6) {
    Vec q = add(b.center, mul(forward, s + b.lead));
    double edge = chart.extent - 2 * chart.cell_size;
    bool blocked = std::abs(q.x) > edge || std::abs(q.y) > edge;
    int i = chart.cell(q.x), j = chart.cell(q.y);
    if (!blocked && (i != x || j != y))
      blocked = !chart.water[j * chart.cells + i];
    if (!blocked) {
      double height;
      if (!chart.height_at(q, height)) {
        valid = false;
        return 0;
      }
      blocked = height > b.shoal;
    }
    if (blocked)
      return 4 * (1 - s / (look + 9)) + .5 + (s <= 18 ? 30 : 0);
  }
  return 0;
}
// Each candidate follows the same turn and straight leg for every obstacle.
struct TrialPath {
  Vec origin, initial_velocity, final_velocity, corner, end;
  double half_turn;
  Vec samples[31];
  int filled = 0;

  TrialPath(const Boat &boat, double course, double speed)
      : origin(boat.center), initial_velocity(mul(direction(boat.yaw), speed)),
        final_velocity(mul(direction(course), speed)),
        half_turn(std::abs(angle(boat.yaw, course)) / boat.turn * .5) {
    corner = add(origin, mul(initial_velocity, std::min(60., half_turn)));
    end = add(corner, mul(final_velocity, 60));
  }

  void sample(int count) {
    for (; filled < count; ++filled) {
      double time = filled * 2, early = std::min(time, half_turn);
      samples[filled] = add(add(origin, mul(initial_velocity, early)),
                            mul(final_velocity, time - early));
    }
  }
};

static double pass(const Boat &b, const Threat &t, TrialPath &path) {
  double clear = t.bound + t.radius + b.radius + std::max(t.keep, 6.) + t.ahead;
  if (point_gap(t.center, {path.origin, path.corner}) > clear &&
      point_gap(t.center, {path.corner, path.end}) > clear)
    return 0;
  int steps = t.yield || t.moored ? 31 : 5;
  path.sample(steps);
  double worst = 0, total = 0;
  for (int k = 0; k < steps; ++k) {
    double time = k * 2;
    Vec me = path.samples[k];
    const Pose &o = t.samples[std::min<size_t>(k, t.samples.size() - 1)];
    double gap = point_gap(me, {o.stern, o.bow}) - t.radius - b.radius;
    double keep = !t.yield && !t.moored ? 6 : t.keep;
    if (t.yield && t.ahead > 0 && dot(sub(me, o.bow), o.heading) > -2)
      keep += t.ahead;
    if (gap < keep) {
      double penalty = (keep - gap) / keep * (1.6 - time / 60) * 6;
      total += penalty;
      if (k)
        worst = std::max(worst, penalty);
    }
  }
  return worst + total / 31;
}
static std::array<double, 4> choose(const Boat &b,
                                    const std::vector<Course> &courses,
                                    const std::vector<Threat> &traffic,
                                    const Chart &chart) {
  bool valid = true;
  int blocker = -1;
  double best = INFINITY, yaw = b.yaw, speed = 0;
  const double preferred = courses[0].yaw, base_speed = b.speed(preferred);
  double base_land = land(b, preferred, base_speed, chart, valid);
  std::vector<Course> candidates;
  for (auto c : courses)
    for (double o : offsets)
      candidates.push_back({c.yaw + o, c.fee + std::abs(o) * 1.2, o});
  for (int k = 0; k < 12; ++k) {
    double h = preferred + k * tau / 12, o = angle(preferred, h);
    if (std::abs(o) > 1)
      candidates.push_back({h, 2 + std::abs(o) * .5, o});
  }
  for (int round = 0; round < 2; ++round) {
    for (auto c : candidates) {
      const double turning = std::abs(angle(c.yaw, b.last)) * .5;
      if (c.fee + turning >= best)
        continue;
      double top = b.speed(c.yaw), ground = land(b, c.yaw, top, chart, valid);
      constexpr double factors[] = {1, .55, .2, 0};
      for (int fi = round ? 1 : 0; fi < (round ? 4 : 1); ++fi) {
        double f = factors[fi], sp = top * f,
               cost = c.fee + (1 - f) * 1.5 + ground + turning;
        if (sp < 1.2)
          cost += 1.5 + std::min(b.slow * .15, 4.);
        double largest = 0;
        int who = -1;
        TrialPath path(b, c.yaw, sp);
        for (size_t t = 0; t < traffic.size() && cost < best; ++t) {
          double penalty = pass(b, traffic[t], path);
          if (traffic[t].yield && c.offset > 0 && penalty > 0)
            penalty += .6;
          if (penalty > largest) {
            largest = penalty;
            who = int(t);
          }
          cost += penalty;
        }
        if (cost < best) {
          best = cost;
          yaw = c.yaw;
          speed = sp;
          blocker = who;
        }
      }
    }
    if (blocker < 0)
      break;
  }
  if (std::abs(angle(yaw, preferred)) > .1 || speed < base_speed * .8) {
    blocker = -1;
    double largest = 0;
    TrialPath preferred_path(b, preferred, base_speed);
    for (size_t i = 0; i < traffic.size(); ++i)
      if (traffic[i].yield) {
        double score = pass(b, traffic[i], preferred_path);
        if (score > largest) {
          largest = score;
          blocker = int(i);
        }
      }
  } else if (blocker >= 0 && !traffic[blocker].yield)
    blocker = -1;
  return {yaw, speed, double(blocker), valid ? double(base_land > 1) : -1.};
}
} // namespace helm
