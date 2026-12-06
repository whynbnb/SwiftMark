#include <stdlib.h>
#include <stdatomic.h>
#include <stddef.h>
#include <stdbool.h>

typedef struct {
    atomic_size_t _value;
} SwiftAtomicCounter;

SwiftAtomicCounter *swift_atomic_counter_create(void) {
    SwiftAtomicCounter *c = malloc(sizeof(SwiftAtomicCounter));
    if (c == NULL) {
        return NULL;
    }
    atomic_init(&c->_value, 0);
    return c;
}

void swift_atomic_counter_destroy(SwiftAtomicCounter *c) {
    if (c != NULL) {
        free(c);
    }
}

size_t swift_atomic_counter_increment(SwiftAtomicCounter *c) {
    return atomic_fetch_add(&c->_value, 1);
}

size_t swift_atomic_counter_get(SwiftAtomicCounter *c) {
    return atomic_load(&c->_value);
}

// MARK: - Atomic bool (stop / timeout flags)

typedef struct {
    atomic_bool _value;
} SwiftAtomicBool;

SwiftAtomicBool *swift_atomic_bool_create(bool value) {
    SwiftAtomicBool *b = malloc(sizeof(SwiftAtomicBool));
    if (b == NULL) {
        return NULL;
    }
    atomic_init(&b->_value, value);
    return b;
}

void swift_atomic_bool_destroy(SwiftAtomicBool *b) {
    if (b != NULL) {
        free(b);
    }
}

void swift_atomic_bool_set(SwiftAtomicBool *b, bool value) {
    atomic_store(&b->_value, value);
}

bool swift_atomic_bool_get(SwiftAtomicBool *b) {
    return atomic_load(&b->_value);
}

// MARK: - Atomic int (first error code)

typedef struct {
    atomic_int _value;
} SwiftAtomicInt;

SwiftAtomicInt *swift_atomic_int_create(int value) {
    SwiftAtomicInt *i = malloc(sizeof(SwiftAtomicInt));
    if (i == NULL) {
        return NULL;
    }
    atomic_init(&i->_value, value);
    return i;
}

void swift_atomic_int_destroy(SwiftAtomicInt *i) {
    if (i != NULL) {
        free(i);
    }
}

void swift_atomic_int_set_if_zero(SwiftAtomicInt *i, int value) {
    int expected = 0;
    atomic_compare_exchange_strong(&i->_value, &expected, value);
}

int swift_atomic_int_get(SwiftAtomicInt *i) {
    return atomic_load(&i->_value);
}
