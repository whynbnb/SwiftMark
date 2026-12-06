#include <stdlib.h>
#include <stdatomic.h>
#include <stddef.h>

typedef struct {
    atomic_size_t _value;
} SwiftAtomicCounter;

SwiftAtomicCounter *swift_atomic_counter_create(void) {
    SwiftAtomicCounter *c = malloc(sizeof(SwiftAtomicCounter));
    atomic_init(&c->_value, 0);
    return c;
}

void swift_atomic_counter_destroy(SwiftAtomicCounter *c) {
    free(c);
}

size_t swift_atomic_counter_increment(SwiftAtomicCounter *c) {
    return atomic_fetch_add(&c->_value, 1);
}

size_t swift_atomic_counter_get(SwiftAtomicCounter *c) {
    return atomic_load(&c->_value);
}
