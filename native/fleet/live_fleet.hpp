#include <unordered_map>
struct LiveHull {
  uint64_t id;
  int consort;
  double half, radius;
  Vec center;
  bool at_berth;
};
static std::vector<LiveHull> fleet;
static std::unordered_map<uint64_t, size_t> ship_index;
static uintptr_t gap_name;
static Type gap_types[] = {I, V, V, F, F};
static GDExtensionVariantGetInternalPtrFunc gap_arg[5];

static void remember_fleet(const Vec *rows, int count) {
  fleet.resize(count);
  bool rebuild = ship_index.size() != size_t(count);
  for (int i = 0; i < count; ++i) {
    const auto r = rows + 11 * i;
    uint64_t id = (uint64_t(r[10].x) << 22) | uint64_t(r[10].y);
    rebuild |= fleet[i].id != id;
    fleet[i] = {id, int(r[8].y), r[8].x, r[4].x, {0, 0}, r[4].y == -1};
    if (!fleet[i].at_berth) {
      visible_poses.erase(id);
      last_bob_sample.erase(id);
    }

  }
  if (rebuild) {
    ship_index.clear();
    for (size_t i = 0; i < fleet.size(); ++i)
      ship_index.emplace(fleet[i].id, i);
  }
}
static double live_gap(uint64_t id, Vec at, Vec heading, double half,
                       double radius) {
  auto found = ship_index.find(id);
  if (found == ship_index.end())
    return NAN;
  size_t self = found->second;
  Vec axis = mul(heading, half);
  Segment mine{sub(at, axis), add(at, axis)};
  double best = INFINITY;
  for (size_t j = 0; j < fleet.size(); ++j) {
    const auto &o = fleet[j];
    if (j == self || o.consort == int(self) || fleet[self].consort == int(j))
      continue;
    double reach = half + radius + 6 + o.half + o.radius;
    if (o.at_berth && (std::abs(o.center.x - at.x) > reach ||
                       std::abs(o.center.y - at.y) > reach))
      continue;
    void *obj = object_from_id(o.id);
    if (!obj)
      continue;
    float t[12];
    if (o.at_berth)
      read_pose(o.id, obj, t);
    else
      call_bound_method(global_transform, obj, nullptr, t);
    Vec center{t[9], t[11]};
    if (std::abs(center.x - at.x) > reach || std::abs(center.y - at.y) > reach)
      continue;
    Vec d{t[2], t[8]};
    float n = length(d);
    d = n > 1e-4f ? Vec{d.x / n, d.y / n} : Vec{0, 1};
    Vec along = mul(d, o.half);
    double gap = hull_gap(mine, {sub(center, along), add(center, along)}) -
                 radius - o.radius;
    best = std::min(best, gap);
  }
  return best;
}
static void gap_ptr(void *, void *, const void *const *args, void *out) {
  *static_cast<double *>(out) = live_gap(*static_cast<const int64_t *>(args[0]),
                                         *static_cast<const Vec *>(args[1]),
                                         *static_cast<const Vec *>(args[2]),
                                         *static_cast<const double *>(args[3]),
                                         *static_cast<const double *>(args[4]));
}
static void gap_call(void *, void *, const void *const *args, int64_t count,
                     void *out, GDExtensionCallError *e) {
  double result = NAN;
  e->error = GDEXTENSION_CALL_OK;
  if (count != 5)
    e->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
  else {
    const void *raw[5];
    for (int i = 0; i < 5; ++i) {
      if (type_of(args[i]) != gap_types[i]) {
        e->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
        e->argument = i;
        e->expected = gap_types[i];
        break;
      }
      raw[i] = gap_arg[i](const_cast<void *>(args[i]));
    }
    if (!e->error)
      gap_ptr(nullptr, nullptr, raw, &result);
  }
  as_float(out, &result);
}
