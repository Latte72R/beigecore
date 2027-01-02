#include <cstdlib>

extern "C" const char *get_env_value(const char *key) {
  const char *value = std::getenv(key);
  return value ? value : "";
}

extern "C" unsigned long long get_input_dpic() {
  return 0;
}
