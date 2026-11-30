#include "course_selection.hpp"
static constexpr Type doubles = GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT64_ARRAY,
                      heights = GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY,
                      bytes = GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY;
static Type course_types[] = {doubles, A, heights, bytes};
static GDExtensionPtrBuiltInMethod course_sizes[4], resize_doubles;
static GDExtensionVariantGetInternalPtrFunc course_inputs[4];
static GDExtensionInterfacePackedFloat64ArrayOperatorIndexConst read_double;
static GDExtensionInterfacePackedFloat32ArrayOperatorIndexConst read_float;
static GDExtensionInterfacePackedByteArrayOperatorIndexConst read_byte;
static GDExtensionInterfacePackedFloat64ArrayOperatorIndex write_double;
static GDExtensionPtrConstructor doubles_new;
static GDExtensionPtrDestructor doubles_free;
static GDExtensionVariantFromTypeConstructorFunc doubles_variant;
static uintptr_t course_name;

static void steer(void *, void *, const void *const *args, void *out) {
  int64_t sizes[4]{};
  for (int i = 0; i < 4; ++i)
    course_sizes[i](const_cast<void *>(args[i]), nullptr, &sizes[i], 0);
  doubles_free(out);
  doubles_new(out, nullptr);
  if (sizes[0] < 21 || sizes[2] == 0 || sizes[3] == 0)
    return;
  const double *x = read_double(args[0], 0);
  const Vec *geometry =
      sizes[1] ? static_cast<const Vec *>(datafn(args[1], 0)) : nullptr;
  helm::Boat boat{{float(x[0]), float(x[1])},
                  x[2],
                  x[3],
                  x[4],
                  x[5],
                  x[6],
                  x[7],
                  x[8],
                  x[9],
                  x[10],
                  x[11] != 0};
  helm::Chart chart{read_float(args[2], 0),
                    read_byte(args[3], 0),
                    int(x[12]),
                    int(x[13]),
                    x[14],
                    x[15],
                    x[16],
                    x[17]};
  if (chart.n < 1 || int64_t(chart.n + 1) * (chart.n + 1) != sizes[2] ||
      chart.cells < 1 || int64_t(chart.cells) * chart.cells != sizes[3])
    return;
  int64_t nc = int64_t(x[18]), nt = int64_t(x[19]), offset = 21, g = 0;
  if (nc < 1 || nc > 2 || nt < 0 || sizes[0] != 21 + 2 * nc + 11 * nt)
    return;
  if (!ship_index.count(static_cast<uint64_t>(x[20])))
    return;
  std::vector<helm::Course> courses;
  for (int i = 0; i < nc; ++i) {
    courses.push_back({x[offset], x[offset + 1], 0});
    offset += 2;
  }
  std::vector<helm::Threat> threats;
  std::vector<std::pair<size_t, int>> order;
  order.reserve(nt + fleet.size());

  for (int i = 0; i < nt; ++i, offset += 11) {
    const double *v = x + offset;
    helm::Threat t{v[0],      v[1],      v[2], v[3], v[4] != 0,
                   v[5] != 0, v[6] != 0, {},   {}};
    if (g >= sizes[1])
      return;
    t.center = geometry[g++];
    int count = int(v[7]);
    if (count == -1) {
      if (g + 3 > sizes[1])
        return;
      Vec p = geometry[g++], dir = geometry[g++], heading = geometry[g++];
      int steps = t.yield || t.moored ? 31 : 5;
      for (int k = 0; k < steps; ++k) {
        double d = v[8] * k * 2.;
        Vec f = heading, c = add(p, mul(dir, d));
        Vec tangent = sub(add(p, mul(dir, d + 3.)),
                          add(p, mul(dir, std::max(d - 3., 0.))));
        if (dot(tangent, tangent) > 1e-6f) {
          float n = length(tangent);
          tangent = {tangent.x / n, tangent.y / n};
          float side = dot(tangent, heading) + .001f;
          f = mul(tangent, side > 0 ? 1.f : (side < 0 ? -1.f : 0.f));
        }
        Vec half = mul(f, v[9]);
        t.samples.push_back({sub(c, half), add(c, half), f});
      }
    } else {
      if (count < 1 || count > 31 || g + 3 * count > sizes[1])
        return;
      for (int k = 0; k < count; ++k) {
        t.samples.push_back({geometry[g], geometry[g + 1], geometry[g + 2]});
        g += 3;
      }
    }
    auto it = v[10] < 0 ? ship_index.end() : ship_index.find(uint64_t(v[10]));
    order.emplace_back(it == ship_index.end() ? fleet.size() + i : it->second,
                       i);
    threats.push_back(std::move(t));
  }
  for (size_t k = 0; k < fleet.size(); ++k) {
    const auto &o = fleet[k];
    if (!o.at_berth)
      continue;
    const double range = 420 + o.half + o.radius;
    if (std::abs(boat.center.x - o.center.x) > range ||
        std::abs(boat.center.y - o.center.y) > range)
      continue;
    void *obj = object_from_id(o.id);
    if (!obj)
      continue;
    float xf[12];
    read_pose(o.id, obj, xf);
    Vec center{xf[9], xf[11]}, forward{xf[2], xf[8]};
    float norm = length(forward);
    forward =
        norm > 1e-4f ? Vec{forward.x / norm, forward.y / norm} : Vec{0, 1};
    Vec along = mul(forward, o.half);
    Vec a = sub(center, along), b = add(center, along);
    Vec lo{std::min(a.x, b.x), std::min(a.y, b.y)},
        hi{std::max(a.x, b.x), std::max(a.y, b.y)};
    helm::Threat t{12,
                   0,
                   o.radius,
                   length(sub(hi, lo)) * .5,
                   false,
                   true,
                   false,
                   add(lo, mul(sub(hi, lo), .5f)),
                   {{a, b, forward}}};
    order.emplace_back(k, int(threats.size()));
    threats.push_back(std::move(t));
  }
  std::sort(order.begin(), order.end());
  std::vector<helm::Threat> ordered;
  ordered.reserve(order.size());
  for (const auto &pair : order)
    ordered.push_back(std::move(threats[pair.second]));
  auto result = helm::choose(boat, courses, ordered, chart);
  if (result[2] >= 0) {
    auto index = order[size_t(result[2])].second;
    result[2] = index < nt ? index : -1;
  }
  if (result[3] < 0)
    return;
  int64_t n = 4, err = 0;
  const void *a[] = {&n};
  resize_doubles(out, a, &err, 1);
  if (!err)
    std::copy(result.begin(), result.end(), write_double(out, 0));
}
static void steer_call(void *, void *, const void *const *args, int64_t argc,
                       void *out, GDExtensionCallError *e) {
  alignas(16) char value[64]{};
  doubles_new(value, nullptr);
  e->error = GDEXTENSION_CALL_OK;
  const void *raw[4];
  if (argc != 4)
    e->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
  else {
    for (int i = 0; i < 4; ++i) {
      if (type_of(args[i]) != course_types[i]) {
        e->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
        e->argument = i;
        e->expected = course_types[i];
        break;
      }
      raw[i] = course_inputs[i](const_cast<void *>(args[i]));
    }
    if (!e->error)
      steer(nullptr, nullptr, raw, value);
  }
  doubles_variant(out, value);
  doubles_free(value);
}
