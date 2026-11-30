#pragma once
#include <limits>

struct Segment {
  Vec stern, bow;
};

static float point_gap_squared(Vec p, Segment s) {
  Vec along = sub(s.bow, s.stern);
  float squared = dot(along, along);
  if (squared == 0) {
    Vec offset = sub(p, s.stern);
    return dot(offset, offset);
  }
  float t = std::clamp(dot(sub(p, s.stern), along) / squared, 0.f, 1.f);
  Vec offset = sub(p, add(s.stern, mul(along, t)));
  return dot(offset, offset);
}

static float point_gap(Vec p, Segment s) {
  return std::sqrt(point_gap_squared(p, s));
}

static float cross(Vec a, Vec b) { return a.x * b.y - a.y * b.x; }

static float hull_gap(Segment a, Segment b) {
  Vec ab = sub(a.bow, a.stern), cd = sub(b.bow, b.stern),
      ac = sub(b.stern, a.stern);
  float det = cross(ab, cd);
  if (det != 0) {
    float u = cross(ac, cd) / det, v = cross(ac, ab) / det;
    if (u >= 0 && u <= 1 && v >= 0 && v <= 1)
      return 0;
  }
  return std::sqrt(std::min({point_gap_squared(a.stern, b),
                             point_gap_squared(a.bow, b),
                             point_gap_squared(b.stern, a),
                             point_gap_squared(b.bow, a)}));
}

// The first pose uses the live visual heading. Following poses use the tangent
// of the sampled path, including the reference's float rounding at map scale.
static float first_limit(const Vec *ship, Segment obstruction,
                         float threshold) {
  const float look = ship[7].x, step = ship[7].y;
  if (!(look > 0 && step > 0))
    return INFINITY;
  const float now = hull_gap({ship[0], ship[1]}, obstruction);
  auto at = [&](float d) { return add(ship[5], mul(ship[6], d)); };
  float previous = 0;
  while (previous < look) {
    float d = std::min(previous + step, look);
    Vec tangent = sub(at(std::min(d + step, look)), at(previous));
    Vec heading = ship[9];
    if (dot(tangent, tangent) > 1e-6f) {
      float norm = length(tangent);
      tangent = {tangent.x / norm, tangent.y / norm};
      float side = dot(tangent, heading) + 0.001f;
      heading = mul(tangent, side < 0 ? -1.f : (side > 0 ? 1.f : 0.f));
    }
    Vec half = mul(heading, ship[8].x), center = at(d);
    float gap = hull_gap({sub(center, half), add(center, half)}, obstruction);
    if (gap < threshold && gap < double(now) - 0.03)
      return previous;
    previous = d;
  }
  return INFINITY;
}
