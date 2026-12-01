#include <array>
#include <unordered_map>
static std::unordered_map<uint64_t, std::array<float, 12>> sleeping_poses;
static std::unordered_map<uint64_t, std::array<float, 12>> visible_poses;
static std::unordered_map<uint64_t, int64_t> last_bob_sample;
struct Plane4 {
  double x, y, z, d;
};
static std::vector<Plane4> view;
static float eye_x, eye_y, eye_z;
static uintptr_t view_name, heading_name;
static bool in_view(float x, float z) {
  for (auto p : view)
    if (p.x * x + p.z * z - p.d > 350)
      return false;
  return true;
}
static void read_pose(uint64_t id, void *obj, float *dst) {
  const auto p = sleeping_poses.find(id);
  if (p != sleeping_poses.end()) {
    std::copy_n(p->second.data(), 12, dst);
    return;
  }
  auto logical = visible_poses.find(id);
  if (logical != visible_poses.end()) {
    std::copy_n(logical->second.data(), 12, dst);
    return;
  }
  call_bound_method(global_transform, obj, nullptr, dst);
}
static GDExtensionVariantFromTypeConstructorFunc vector_variant;
static void heading_ptr(void *, void *, const void *const *a, void *out) {
  auto id = *static_cast<const int64_t *>(a[0]);
  auto it = sleeping_poses.find(id);
  Vec heading{0, 0};
  if (it != sleeping_poses.end() || visible_poses.count(id)) {
    auto &t = it != sleeping_poses.end() ? it->second : visible_poses[id];
    Vec forward{t[2], t[8]};
    float n = length(forward);
    heading = n > 1e-4f ? Vec{forward.x / n, forward.y / n} : Vec{0, 1};
  }
  *static_cast<Vec *>(out) = heading;
}
static void heading_call(void *, void *, const void *const *args, int64_t n,
                         void *out, GDExtensionCallError *e) {
  Vec v{};
  e->error = GDEXTENSION_CALL_OK;
  if (n != 1 || type_of(args[0]) != I)
    e->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
  else {
    const void *a[] = {inner[12](const_cast<void *>(args[0]))};
    heading_ptr(nullptr, nullptr, a, &v);
  }
  vector_variant(out, &v);
}
