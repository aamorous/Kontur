// std:reflect is a compiler intrinsic module; this file documents its API.
// It does not install a runtime registry or permit access to fields by name.
package reflect

// reflect.fields[T]() -> reflect.Field[N], in declaration order.
// N counts fields visible from the calling package; private fields from other
// packages are omitted. T must be a resolved Kontur struct with known layout.
// A struct with no visible fields returns an empty intrinsic array (N = 0).
// Its C representation reserves one unused cell; .len and iteration remain 0.
// User-written fixed array types still require positive extents.
// The complete result is constant and can initialize a const declaration:
//
//     import "std:reflect"
//     const FIELDS = reflect.fields[Player]()
//     for field in FIELDS {
//         fmt.println("{field.name}: {field.type_name}, offset {field.offset}")
//     }
//
// reflect.Field is a nominal immutable type created by the compiler:
//     name: &string       -- the declared field name, static storage
//     type_name: &string  -- its Kontur type name, static storage
//     offset: int             -- byte offset in T for the selected target
//     size: int               -- byte size of the field's type
//     align: int              -- effective member alignment, including @packed
//                                and @align on a field
// Its fields can be read and its values copied. User-written constructors and
// writes to its fields are rejected. Ordinary structs still cannot store views.
//
// reflect.name[T]() -> &string: the Kontur type name in static storage.
// reflect.size[T]() -> int: byte size for the selected target.
// reflect.align[T]() -> int: required alignment for the selected target.
// These expressions are constant as well. Generic templates, void, opaque C
// types and unsupported runtime layouts are rejected instead of approximated.
