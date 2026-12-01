// A contiguous run of sleeping boats advances in scene order. If any boat is
// due, transfer the whole run back before processing this tick's departures.
static uintptr_t step_name;
static void step_berths(void *, void *, const void *const *args, void *out) {
  int64_t size = 0;
  course_sizes[0](const_cast<void *>(args[0]), nullptr, &size, 0);
  doubles_free(out);
  doubles_new(out, nullptr);
  if (size < 7 || size % 7)
    return;
  const double dt = *static_cast<const double *>(args[1]),
               minutes = *static_cast<const double *>(args[2]);
  const double *input = read_double(args[0], 0);
  for (int64_t i = 0; i < size; i += 7)
    if (input[i + 2] <= minutes || !object_from_id(uint64_t(input[i])))
      return;
  const void *resize[] = {&size};
  int64_t code = 0;
  resize_doubles(out, resize, &code, 1);
  if (code)
    return;
  auto dest = write_double(out, 0);
  for (int64_t i = 0; i < size; i += 7) {
    const double *current = input + i;
    double *row = dest + i;
    std::copy_n(current, 7, row);
    int64_t boat = int64_t(row[0]);
    row[1] += dt;
    row[2] -= minutes;
    row[3] += dt;
    Vec center{float(row[5]), float(row[6])};
    const void *pose[] = {&boat, row + 1, row + 4, &center};
    move_berthed(nullptr, nullptr, pose, nullptr);
  }
}
static void step_call(void *, void *, const void *const *args, int64_t count,
                      void *out, GDExtensionCallError *e) {
  alignas(16) char value[64]{};
  doubles_new(value, nullptr);
  e->error = GDEXTENSION_CALL_OK;
  if (count == 3 && type_of(args[0]) == doubles && type_of(args[1]) == F &&
      type_of(args[2]) == F) {
    const void *a[] = {course_inputs[0](const_cast<void *>(args[0])),
                       inner[3](const_cast<void *>(args[1])),
                       inner[3](const_cast<void *>(args[2]))};
    step_berths(nullptr, nullptr, a, value);
  } else
    e->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
  doubles_variant(out, value);
  doubles_free(value);
}
