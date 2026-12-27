#include <cstdio>

template <typename T>
constexpr T answer() {
    if constexpr (sizeof(T) >= 2) {
        return 42;
    }
    return 0;
}

static_assert(answer<int>() == 42);

int main() {
    std::printf("%d\n", answer<int>());
}
