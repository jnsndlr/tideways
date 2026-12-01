#include "gdextension_interface.h"
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <string>
#include <tuple>
#include <vector>
using namespace std;
static GDExtensionInterfaceGetProcAddress resolve_api;
static GDExtensionClassLibraryPtr library;
template <typename T> T api(const char *s) {
  return reinterpret_cast<T>(resolve_api(s));
}
using Type = GDExtensionVariantType;
static constexpr auto V = GDEXTENSION_VARIANT_TYPE_VECTOR2,
                      F = GDEXTENSION_VARIANT_TYPE_FLOAT,
                      A = GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR2_ARRAY,
                      I = GDEXTENSION_VARIANT_TYPE_INT;
static constexpr Type types[] = {V, V, V, F, F, F, F, F, F, A, A, A, I};
static constexpr int argc = sizeof(types) / sizeof(Type);
struct Vec {
  float x, y;
};
static Vec add(Vec a, Vec b) { return {a.x + b.x, a.y + b.y}; }
static Vec sub(Vec a, Vec b) { return {a.x - b.x, a.y - b.y}; }
static Vec mul(Vec a, float f) { return {a.x * f, a.y * f}; }
static float dot(Vec a, Vec b) { return a.x * b.x + a.y * b.y; }
static float length(Vec v) { return sqrtf(dot(v, v)); }
static GDExtensionPtrBuiltInMethod sizefn;
static GDExtensionInterfacePackedVector2ArrayOperatorIndexConst datafn;
static double score(const void *const *args) {
  auto vec = [&](int i) { return *static_cast<const Vec *>(args[i]); };
  auto number = [&](int i) { return *static_cast<const double *>(args[i]); };
  int64_t n = 0;
  const Vec *data[3];
  for (int i = 0; i < 3; ++i) {
    int64_t m = 0;
    sizefn(const_cast<void *>(args[9 + i]), nullptr, &m, 0);
    if (!m || (i && m != n))
      return 0;
    n = m;
    data[i] = static_cast<const Vec *>(datafn(args[9 + i], 0));
  }
  auto p = vec(0), u = mul(vec(1), number(4)), v = mul(vec(2), number(4));
  double turn = number(3) * 0.5, my = number(5), radius = number(6),
         keep = number(7), ahead = number(8), worst = 0, total = 0;
  for (int k = 0; k < min<int64_t>(31, *static_cast<const int64_t *>(args[12]));
       ++k) {
    int pos = min<int64_t>(k, n - 1);
    double t = k * 2., early = min(t, turn);
    Vec me = add(add(p, mul(u, early)), mul(v, t - early)), a = data[0][pos],
        b = data[1][pos];
    Vec ab = sub(b, a);
    float sq = dot(ab, ab);
    Vec cp =
        sq > 0 ? add(a, mul(ab, clamp(dot(sub(me, a), ab) / sq, 0.f, 1.f))) : a;
    double gap = length(sub(me, cp)) - radius - my;
    double stay =
        keep + (ahead > 0 && dot(sub(me, b), data[2][pos]) > -2 ? ahead : 0);
    if (gap < stay) {
      double pen = (stay - gap) / stay * (1.6 - t / 60.) * 6.;
      total += pen;
      if (k)
        worst = max(worst, pen);
    }
  }
  return worst + total / 31.;
}
static void ptr(void *, void *, const void *const *a, void *out) {
  *static_cast<double *>(out) = score(a);
}
static GDExtensionVariantGetInternalPtrFunc inner[argc];
static GDExtensionInterfaceVariantGetType type_of;
static GDExtensionVariantFromTypeConstructorFunc as_float;
static void call(void *, void *, const void *const *a, int64_t n, void *out,
                 GDExtensionCallError *e) {
  double result = 0;
  e->error = GDEXTENSION_CALL_OK;
  if (n != argc)
    e->error = n < argc ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS
                        : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
  else {
    const void *raw[argc];
    for (int j = 0; j < argc; ++j) {
      if (type_of(a[j]) != types[j]) {
        e->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
        e->argument = j;
        e->expected = types[j];
        break;
      }
      raw[j] = inner[j](const_cast<void *>(a[j]));
    }
    if (e->error == GDEXTENSION_CALL_OK)
      result = score(raw);
  }
  as_float(out, &result);
}
static uintptr_t names[argc + 5] = {}, emptystr = 0;
static GDExtensionPtrConstructor array_new;
static GDExtensionPtrDestructor array_drop;
static GDExtensionPtrBuiltInMethod array_resize;
static GDExtensionInterfacePackedVector2ArrayOperatorIndex data_mut;
static GDExtensionVariantFromTypeConstructorFunc array_variant;
static uintptr_t batch_name, resize_name;
#include "straight_clearance.hpp"
static GDExtensionInterfaceObjectGetInstanceFromId object_from_id;
static GDExtensionInterfaceObjectMethodBindPtrcall call_bound_method;
static GDExtensionMethodBindPtr global_transform;
static uintptr_t node_name, global_name;
#include "visible_berths.hpp"

#include "live_fleet.hpp"
static void batch(void *, void *, const void *const *args, void *out) {
  int64_t size = 0;
  sizefn(const_cast<void *>(args[0]), nullptr, &size, 0);
  vector<Vec> result;
  if (size > 0 && size % 11 == 0) {
    const Vec *input = static_cast<const Vec *>(datafn(args[0], 0));
    int n = size / 11;
    remember_fleet(input, n);
    vector<Vec> snapshot(input, input + size);
    Vec *rows = snapshot.data();
    for (int j = 0; j < n; ++j) {
      Vec *r = rows + 11 * j;
      if (r[4].y != -1)
        continue;
      auto id = (uint64_t(r[5].x) << 22) | uint64_t(r[5].y);
      void *obj = object_from_id(id);
      if (!obj)
        continue;
      float t[12];
      read_pose(id, obj, t);
      Vec center{t[9], t[11]}, heading{t[2], t[8]};
      fleet[j].center = center;
      const float norm = length(heading);
      heading =
          norm > 1e-4f ? Vec{heading.x / norm, heading.y / norm} : Vec{0, 1};
      Vec half = mul(heading, r[8].x);
      r[0] = sub(center, half);
      r[1] = add(center, half);
      r[4].y = 0;
    }
    float still_reach = 0;
    for (int j = 0; j < n; ++j) {
      const auto *r = rows + 11 * j;
      if (r[4].y == 0)
        still_reach =
            max(still_reach, length(sub(r[1], r[0])) / 2 + r[4].x + 0.05f);
    }
    vector<tuple<int, int, int>> stationary;
    for (int i = 0; i < n; ++i) {
      const auto *r = rows + i * 11;
      if (r[4].y == 0)
        continue;
      stationary.clear();
      float clearance = INFINITY;
      int blocker = -1;
      auto consider = [&](int other) {
        if (r[4].y != 3) {
          result.push_back({float(i), float(other)});
          return;
        }
        const Vec *o = rows + 11 * other;
        if (r[8].y == other || o[8].y == i)
          return;
        float limit = first_limit(r, {o[0], o[1]}, r[4].x + o[4].x + 1.2f);
        if (limit < clearance) {
          clearance = limit;
          blocker = other;
        }
      };
      float rad = r[4].x;
      int cx = floorf((r[2].x - rad - still_reach - 1.2f) / 64),
          cy = floorf((r[2].y - rad - still_reach - 1.2f) / 64);
      for (int j = 0; j < n; ++j) {
        if (i == j)
          continue;
        const auto *o = rows + 11 * j;
        if (r[4].y == 1 && o[4].y != 0) {
          result.push_back({float(i), float(j)});
          continue;
        }
        float t = rad + o[4].x + 1.251f;
        float left = min(o[0].x, o[1].x), top = min(o[0].y, o[1].y);
        if (left > r[3].x + t || top > r[3].y + t ||
            max(o[0].x, o[1].x) < r[2].x - t ||
            max(o[0].y, o[1].y) < r[2].y - t)
          continue;
        if (o[4].y != 0)
          consider(j);
        else
          stationary.emplace_back(max(cx, int(floorf(left / 64))),
                                  max(cy, int(floorf(top / 64))), j);
      }
      sort(stationary.begin(), stationary.end());
      for (auto &row : stationary)
        consider(std::get<2>(row));
      if (blocker >= 0) {
        result.push_back({float(-i - 1), float(blocker)});
        result.push_back({-INFINITY, clearance});
      }
    }
  }
  array_drop(out);
  array_new(out, nullptr);
  int64_t len = result.size();
  const void *args2[] = {&len};
  int64_t code = 0;
  array_resize(out, args2, &code, 1);
  if (len && code == 0)
    copy(result.begin(), result.end(), static_cast<Vec *>(data_mut(out, 0)));
}
static void batch_call(void *, void *, const void *const *args, int64_t count,
                       void *out, GDExtensionCallError *e) {
  alignas(16) char arr[64]{};
  array_new(arr, nullptr);
  e->error = GDEXTENSION_CALL_OK;
  if (count != 1 || type_of(args[0]) != A)
    e->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
  else {
    const void *a[] = {inner[9](const_cast<void *>(args[0]))};
    batch(nullptr, nullptr, a, arr);
  }
  array_variant(out, arr);
  array_drop(arr);
}
#include "berth_pose.hpp"
#include "course_binding.hpp"

#include "berth_tick.hpp"
static void view_ptr(void *, void *, const void *const *a, void *) {
  int64_t size = 0;
  course_sizes[0](const_cast<void *>(a[0]), nullptr, &size, 0);
  view.clear();
  if (size == 27) {
    auto v = read_double(a[0], 0);
    eye_x = v[24];
    eye_y = v[25];
    eye_z = v[26];
    for (int i = 0; i < 24; i += 4)
      view.push_back({v[i], v[i + 1], v[i + 2], v[i + 3]});
  }
  for (auto it = sleeping_poses.begin(); it != sleeping_poses.end();) {
    void *obj = object_from_id(it->first);
    if (!obj) {
      it = sleeping_poses.erase(it);
      continue;
    }
    const auto &t = it->second;
    if (!in_view(t[9], t[11])) {
      ++it;
      continue;
    }
    const void *argv[] = {t.data()};
    call_bound_method(set_boat_transform, obj, argv, nullptr);
    it = sleeping_poses.erase(it);
  }
}
static void view_call(void *, void *, const void *const *args, int64_t n,
                      void *out, GDExtensionCallError *e) {
  nil_variant(out);
  e->error = GDEXTENSION_CALL_OK;
  if (n != 1 || type_of(args[0]) != doubles)
    e->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
  else {
    const void *a[] = {course_inputs[0](const_cast<void *>(args[0]))};
    view_ptr(nullptr, nullptr, a, nullptr);
  }
}
static uintptr_t forget_name;
static void forget_ptr(void *, void *, const void *const *args, void *) {
  const auto id = *static_cast<const int64_t *>(args[0]);
  sleeping_poses.erase(id);
  visible_poses.erase(id);
  last_bob_sample.erase(id);
}
static void forget_call(void *, void *, const void *const *args, int64_t n,
                        void *out, GDExtensionCallError *err) {
  nil_variant(out);
  err->error = GDEXTENSION_CALL_OK;
  if (n != 1 || type_of(args[0]) != I) {
    err->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
    return;
  }
  const void *raw[] = {inner[12](const_cast<void *>(args[0]))};
  forget_ptr(nullptr, nullptr, raw, nullptr);
}
static void init(void *, GDExtensionInitializationLevel level) {
  if (level != GDEXTENSION_INITIALIZATION_SCENE)
    return;
  auto name = api<GDExtensionInterfaceStringNameNewWithLatin1Chars>(
      "string_name_new_with_latin1_chars");
  name(&node_name, "Node3D", 0);
  name(&global_name, "get_global_transform", 0);
  object_from_id = api<GDExtensionInterfaceObjectGetInstanceFromId>(
      "object_get_instance_from_id");
  call_bound_method = api<GDExtensionInterfaceObjectMethodBindPtrcall>(
      "object_method_bind_ptrcall");
  global_transform = api<GDExtensionInterfaceClassdbGetMethodBind>(
      "classdb_get_method_bind")(&node_name, &global_name, 3229777777);
  name(names, "FleetKernelNative", 0);
  name(names + 1, "Object", 0);
  name(names + 2, "score", 0);
  name(names + 3, "size", 0);
  name(names + 4, "", 0);
  api<GDExtensionInterfaceStringNewWithUtf8Chars>("string_new_with_utf8_chars")(
      &emptystr, "");
  auto prop = [](Type t, uintptr_t *label) {
    GDExtensionPropertyInfo p{};
    p.type = t;
    p.name = label;
    p.class_name = names + 4;
    p.hint_string = &emptystr;
    p.usage = 6;
    return p;
  };
  GDExtensionClassCreationInfo6 info{};
  info.is_abstract = 1;
  info.is_exposed = 1;
  api<GDExtensionInterfaceClassdbRegisterExtensionClass6>(
      "classdb_register_extension_class6")(library, names, names + 1, &info);
  GDExtensionPropertyInfo ret = prop(F, names + 4), inputs[argc];
  GDExtensionClassMethodArgumentMetadata meta[argc]{};
  auto getter = api<GDExtensionInterfaceGetVariantGetInternalPtrFunc>(
      "variant_get_ptr_internal_getter");
  for (int j = 0; j < argc; ++j) {
    name(names + 5 + j, ("arg" + to_string(j)).c_str(), 0);
    inputs[j] = prop(types[j], names + 5 + j);
    inner[j] = getter(types[j]);
  }
  type_of = api<GDExtensionInterfaceVariantGetType>("variant_get_type");
  as_float = api<GDExtensionInterfaceGetVariantFromTypeConstructor>(
      "get_variant_from_type_constructor")(F);
  sizefn = api<GDExtensionInterfaceVariantGetPtrBuiltinMethod>(
      "variant_get_ptr_builtin_method")(A, names + 3, 3173160232);
  datafn = api<GDExtensionInterfacePackedVector2ArrayOperatorIndexConst>(
      "packed_vector2_array_operator_index_const");
  GDExtensionClassMethodInfo m{};
  m.name = names + 2;
  m.call_func = call;
  m.ptrcall_func = ptr;
  m.method_flags =
      GDEXTENSION_METHOD_FLAG_STATIC | GDEXTENSION_METHOD_FLAG_NORMAL;
  m.has_return_value = 1;
  m.return_value_info = &ret;
  m.arguments_info = inputs;
  m.argument_count = argc;
  m.arguments_metadata = meta;
  api<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>(
      "classdb_register_extension_class_method")(library, names, &m);
  name(&batch_name, "candidates", 0);
  name(&resize_name, "resize", 0);
  array_new = api<GDExtensionInterfaceVariantGetPtrConstructor>(
      "variant_get_ptr_constructor")(A, 0);
  array_drop = api<GDExtensionInterfaceVariantGetPtrDestructor>(
      "variant_get_ptr_destructor")(A);
  array_variant = api<GDExtensionInterfaceGetVariantFromTypeConstructor>(
      "get_variant_from_type_constructor")(A);
  data_mut = api<GDExtensionInterfacePackedVector2ArrayOperatorIndex>(
      "packed_vector2_array_operator_index");
  array_resize = api<GDExtensionInterfaceVariantGetPtrBuiltinMethod>(
      "variant_get_ptr_builtin_method")(A, &resize_name, 848867239);
  auto array_ret = prop(A, names + 4), array_in = prop(A, names + 5);
  m.name = &batch_name;
  m.argument_count = 1;
  m.return_value_info = &array_ret;
  m.arguments_info = &array_in;
  m.ptrcall_func = batch;
  m.call_func = batch_call;
  api<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>(
      "classdb_register_extension_class_method")(library, names, &m);
  name(&berth_method_name, "move_berthed", 0);
  name(&transform_setter_name, "set_transform", 0);
  set_boat_transform =
      api<GDExtensionInterfaceClassdbGetMethodBind>("classdb_get_method_bind")(
          &node_name, &transform_setter_name, 2952846383);
  nil_variant = api<GDExtensionInterfaceVariantNewNil>("variant_new_nil");
  Type bt[] = {I, F, F, V};
  GDExtensionPropertyInfo bi[4];
  for (int i = 0; i < 4; ++i) {
    bi[i] = prop(bt[i], names + 5 + i);
    berth_arg[i] = getter(bt[i]);
  }
  m.name = &berth_method_name;
  m.argument_count = 4;
  m.arguments_info = bi;
  m.ptrcall_func = move_berthed;
  m.call_func = berth_call;
  m.has_return_value = 0;
  m.return_value_info = nullptr;
  api<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>(
      "classdb_register_extension_class_method")(library, names, &m);

  name(&course_name, "steer", 0);
  read_double = api<GDExtensionInterfacePackedFloat64ArrayOperatorIndexConst>(
      "packed_float64_array_operator_index_const");
  read_float = api<GDExtensionInterfacePackedFloat32ArrayOperatorIndexConst>(
      "packed_float32_array_operator_index_const");
  read_byte = api<GDExtensionInterfacePackedByteArrayOperatorIndexConst>(
      "packed_byte_array_operator_index_const");
  write_double = api<GDExtensionInterfacePackedFloat64ArrayOperatorIndex>(
      "packed_float64_array_operator_index");
  doubles_new = api<GDExtensionInterfaceVariantGetPtrConstructor>(
      "variant_get_ptr_constructor")(doubles, 0);
  doubles_free = api<GDExtensionInterfaceVariantGetPtrDestructor>(
      "variant_get_ptr_destructor")(doubles);
  doubles_variant = api<GDExtensionInterfaceGetVariantFromTypeConstructor>(
      "get_variant_from_type_constructor")(doubles);
  auto method = api<GDExtensionInterfaceVariantGetPtrBuiltinMethod>(
      "variant_get_ptr_builtin_method");
  resize_doubles = method(doubles, &resize_name, 848867239);
  for (int i = 0; i < 4; ++i) {
    course_sizes[i] = method(course_types[i], names + 3, 3173160232);
    course_inputs[i] = getter(course_types[i]);
    bi[i] = prop(course_types[i], names + 5 + i);
  }
  auto course_ret = prop(doubles, names + 4);
  m.name = &course_name;
  m.arguments_info = bi;
  m.ptrcall_func = steer;
  m.call_func = steer_call;
  m.has_return_value = 1;
  m.return_value_info = &course_ret;
  api<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>(
      "classdb_register_extension_class_method")(library, names, &m);

  name(&step_name, "step_berths", 0);
  bi[0] = prop(doubles, names + 5);
  bi[1] = prop(F, names + 6);
  bi[2] = prop(F, names + 7);
  m.name = &step_name;
  m.argument_count = 3;
  m.arguments_info = bi;
  m.ptrcall_func = step_berths;
  m.call_func = step_call;
  api<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>(
      "classdb_register_extension_class_method")(library, names, &m);

  name(&gap_name, "hull_gap", 0);
  GDExtensionPropertyInfo gp[5];
  for (int i = 0; i < 5; ++i) {
    gp[i] = prop(gap_types[i], names + 5 + i);
    gap_arg[i] = getter(gap_types[i]);
  }
  m.name = &gap_name;
  m.argument_count = 5;
  m.arguments_info = gp;
  m.ptrcall_func = gap_ptr;
  m.call_func = gap_call;
  m.has_return_value = 1;
  m.return_value_info = &ret;
  api<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>(
      "classdb_register_extension_class_method")(library, names, &m);

  name(&view_name, "camera_planes", 0);
  bi[0] = prop(doubles, names + 5);
  m.name = &view_name;
  m.argument_count = 1;
  m.arguments_info = bi;
  m.ptrcall_func = view_ptr;
  m.call_func = view_call;
  m.has_return_value = 0;
  m.return_value_info = nullptr;
  api<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>(
      "classdb_register_extension_class_method")(library, names, &m);
  name(&heading_name, "sleeping_heading", 0);
  bi[0] = prop(I, names + 5);
  auto heading_ret = prop(V, names + 4);
  vector_variant = api<GDExtensionInterfaceGetVariantFromTypeConstructor>(
      "get_variant_from_type_constructor")(V);
  m.name = &heading_name;
  m.arguments_info = bi;
  m.ptrcall_func = heading_ptr;
  m.call_func = heading_call;
  m.has_return_value = 1;
  m.return_value_info = &heading_ret;
  api<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>(
      "classdb_register_extension_class_method")(library, names, &m);
  name(&forget_name, "forget_boat", 0);
  m.name = &forget_name;
  m.ptrcall_func = forget_ptr;
  m.call_func = forget_call;
  m.has_return_value = 0;
  m.return_value_info = nullptr;
  api<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>(
      "classdb_register_extension_class_method")(library, names, &m);
}
static void finish(void *, GDExtensionInitializationLevel l) {
  if (l != GDEXTENSION_INITIALIZATION_SCENE)
    return;
  api<GDExtensionInterfaceClassdbUnregisterExtensionClass>(
      "classdb_unregister_extension_class")(library, names);
  auto del = api<GDExtensionInterfaceVariantGetPtrDestructor>(
      "variant_get_ptr_destructor");
  del(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&batch_name);
  del(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&resize_name);
  del(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&view_name);
  del(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&heading_name);
  del(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&forget_name);
  del(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&gap_name);
  del(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&step_name);
  del(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&course_name);
  del(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&berth_method_name);
  del(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&transform_setter_name);
  del(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&node_name);
  del(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&global_name);
  for (auto &v : names)
    del(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&v);
  del(GDEXTENSION_VARIANT_TYPE_STRING)(&emptystr);
}
#if defined(_WIN32)
#define FLEET_EXPORT __declspec(dllexport)
#else
#define FLEET_EXPORT __attribute__((visibility("default")))
#endif
extern "C" FLEET_EXPORT GDExtensionBool harbor_init(GDExtensionInterfaceGetProcAddress p,
                                       GDExtensionClassLibraryPtr lib,
                                       GDExtensionInitialization *i) {
  resolve_api = p;
  library = lib;
  i->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
  i->initialize = init;
  i->deinitialize = finish;
  return 1;
}
