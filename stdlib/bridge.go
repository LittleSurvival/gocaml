// This runtime is built independently of user source. exports.go records
// the symbols of the pinned standard library, not calls from a program.
package main

/*
#include <stdint.h>
#include <stdlib.h>

// Only pointers produced by the compiler's Callback operation reach here.
static inline uint64_t invoke(uintptr_t fn, int n, uint64_t a, uint64_t b, uint64_t c) {
    switch(n) {
    case 0: return ((uint64_t (*)(void))fn)();
    case 1: return ((uint64_t (*)(uint64_t))fn)(a);
    case 2: return ((uint64_t (*)(uint64_t,uint64_t))fn)(a,b);
    case 3: return ((uint64_t (*)(uint64_t,uint64_t,uint64_t))fn)(a,b,c);
    default: abort();
    }
}
*/
import "C"

import (
	"fmt"
	"math"
	"os"
	"reflect"
	"runtime"
	"strings"
	"sync"
	"unsafe"
)

func main() {}

// Only integer tokens cross the ABI for Go objects. The Go heap (including
// pointers inside interfaces) stays visible to Go's collector.
type object struct {
	refs  uint64
	value reflect.Value
}

var handles = struct {
	sync.Mutex
	serial uint64
	live   map[uint64]*object
}{live: make(map[uint64]*object)}

func put(value reflect.Value) uint64 {
	switch value.Kind() {
	case reflect.Interface, reflect.Pointer, reflect.Func, reflect.Chan, reflect.Map, reflect.Slice:
		if value.IsNil() {
			return 0
		}
	}
	if value.CanAddr() || value.Kind() == reflect.Struct || value.Kind() == reflect.Array {
		// A field or element read copies its descriptor, including when
		// the value itself is a reference. Replacing the source slot must
		// not rebind a previously loaded value.
		dst := reflect.New(value.Type()).Elem()
		dst.Set(value)
		value = dst
	}
	handles.Lock()
	defer handles.Unlock()
	handles.serial++
	handles.live[handles.serial] = &object{1, value}
	return handles.serial
}

func get(id uint64) reflect.Value {
	handles.Lock()
	defer handles.Unlock()
	return handles.live[id].value
}

//export gocaml_retain
func gocaml_retain(id C.uint64_t) {
	if id == 0 {
		return
	}
	handles.Lock()
	defer handles.Unlock()
	handles.live[uint64(id)].refs++
}

//export gocaml_release
func gocaml_release(id C.uint64_t) {
	if id == 0 {
		return
	}
	handles.Lock()
	defer handles.Unlock()
	h := handles.live[uint64(id)]
	h.refs--
	if h.refs == 0 {
		delete(handles.live, uint64(id))
	}
}

// Only scalar arrays may be shared across the native ABI. Keep their Go
// allocations pinned until the C runtime drops its last reference. Repeated
// exports of the same address may have different lengths or capacities.
type block struct {
	pin        runtime.Pinner
	ptr        unsafe.Pointer
	size, refs uint64
}

var blocks = struct {
	sync.Mutex
	live map[uint64]*block
}{live: make(map[uint64]*block)}

func pin(ptr unsafe.Pointer, size uint64) uint64 {
	blocks.Lock()
	defer blocks.Unlock()
	id := uint64(uintptr(ptr))
	b := blocks.live[id]
	if b == nil {
		b = &block{ptr: ptr}
		b.pin.Pin(ptr)
		blocks.live[id] = b
	}
	b.size = max(b.size, size)
	b.refs++
	return id
}

//export gocaml_backing
func gocaml_backing(n C.uint64_t) C.uint64_t {
	words := make([]uint64, (uint64(n)+7)/8)
	return C.uint64_t(pin(unsafe.Pointer(&words[0]), uint64(n)))
}

//export gocaml_unpin
func gocaml_unpin(id C.uint64_t) {
	blocks.Lock()
	defer blocks.Unlock()
	b := blocks.live[uint64(id)]
	b.refs--
	if b.refs == 0 {
		b.pin.Unpin()
		delete(blocks.live, uint64(id))
	}
}

func asSlice[T any](ptr unsafe.Pointer, n int) reflect.Value {
	return reflect.ValueOf(unsafe.Slice((*T)(ptr), n))
}

func pinned(owner uint64, elem reflect.Type, n int) reflect.Value {
	blocks.Lock()
	defer blocks.Unlock()
	b := blocks.live[owner]
	if b == nil {
		return reflect.Value{}
	}
	if uint64(n) > b.size/uint64(elem.Size()) {
		panic("out-of-range pinned slice")
	}
	switch elem.Kind() {
	case reflect.Int:
		return asSlice[int](b.ptr, n)
	case reflect.Uint:
		return asSlice[uint](b.ptr, n)
	case reflect.Int8:
		return asSlice[int8](b.ptr, n)
	case reflect.Uint8:
		return asSlice[uint8](b.ptr, n)
	case reflect.Int16:
		return asSlice[int16](b.ptr, n)
	case reflect.Uint16:
		return asSlice[uint16](b.ptr, n)
	case reflect.Int32:
		return asSlice[int32](b.ptr, n)
	case reflect.Uint32:
		return asSlice[uint32](b.ptr, n)
	case reflect.Int64:
		return asSlice[int64](b.ptr, n)
	case reflect.Uint64:
		return asSlice[uint64](b.ptr, n)
	case reflect.Uintptr:
		return asSlice[uintptr](b.ptr, n)
	case reflect.Bool:
		return asSlice[bool](b.ptr, n)
	default:
		panic("non-scalar pinned slice")
	}
}

// Slots are tag, scalar bits or address, length, capacity and backing owner.
type slot struct{ tag, data, length, capacity, owner uint64 }

var primitives = []reflect.Type{
	nil, reflect.TypeOf(int(0)), reflect.TypeOf(uint(0)), reflect.TypeOf(int8(0)),
	reflect.TypeOf(uint8(0)), reflect.TypeOf(int16(0)), reflect.TypeOf(uint16(0)),
	reflect.TypeOf(int32(0)), reflect.TypeOf(uint32(0)), reflect.TypeOf(int64(0)),
	reflect.TypeOf(uint64(0)), reflect.TypeOf(uintptr(0)), reflect.TypeOf(false),
	reflect.TypeOf(""), reflect.TypeOf(float32(0)), reflect.TypeOf(float64(0)),
}

func native(name string) reflect.Type {
	if t := nativeTypes[name]; t != nil {
		return t
	}
	for _, t := range primitives[1:] {
		if name == t.String() {
			return t
		}
	}
	switch name {
	case "any":
		return reflect.TypeOf((*any)(nil)).Elem()
	case "error":
		return reflect.TypeOf((*error)(nil)).Elem()
	case "complex64":
		return reflect.TypeOf(complex64(0))
	case "complex128":
		return reflect.TypeOf(complex128(0))
	}
	if strings.HasPrefix(name, "map[") {
		if i := strings.IndexByte(name, ']'); i > 4 {
			k, v := native(name[4:i]), native(name[i+1:])
			if k != nil && k.Comparable() && v != nil {
				return reflect.MapOf(k, v)
			}
		}
	}
	if strings.HasPrefix(name, "*") {
		if elem := native(name[1:]); elem != nil {
			return reflect.PointerTo(elem)
		}
	}
	if strings.HasPrefix(name, "[]") {
		if elem := native(name[2:]); elem != nil {
			return reflect.SliceOf(elem)
		}
	}
	return nil
}

func raw(ptr uint64, size int) []byte {
	if size == 0 {
		return nil
	}
	if ptr == 0 || size < 0 {
		panic("invalid native buffer")
	}
	return unsafe.Slice((*byte)(unsafe.Pointer(uintptr(ptr))), size)
}

func region(v reflect.Value, n int) []byte {
	if n == 0 {
		return nil
	}
	return unsafe.Slice((*byte)(v.UnsafePointer()), n*int(v.Type().Elem().Size()))
}

// Mirror each distinct owner only once. A library may keep arguments after
// the call, so giving it a view of compiler-managed memory would be unsafe.
// Slices of the same owner share this mirror even if their windows overlap.
type mirror struct {
	owner  uint64
	elem   reflect.Type
	n      int
	values reflect.Value
	shared bool
}

func mirrors(args []slot) map[uint64]*mirror {
	groups := make(map[uint64]*mirror)
	for _, s := range args {
		if s.tag < 100 || s.tag >= 200 || s.data == 0 {
			continue
		}
		t := primitives[s.tag-100]
		if s.owner == 0 || s.data < s.owner || s.length > s.capacity {
			panic("bad slice slot")
		}
		offset := (s.data - s.owner) / uint64(t.Size())
		size := int(offset + s.capacity)
		m := groups[s.owner]
		if m == nil {
			m = &mirror{owner: s.owner, elem: t}
			groups[s.owner] = m
		}
		if m.elem != t {
			panic("mixed owner types")
		}
		if size > m.n {
			m.n = size
		}
	}
	for _, m := range groups {
		if v := pinned(m.owner, m.elem, m.n); v.IsValid() {
			m.values, m.shared = v, true
			continue
		}
		m.values = reflect.MakeSlice(reflect.SliceOf(m.elem), m.n, m.n)
		buf := region(m.values, m.n)
		copy(buf, raw(m.owner, len(buf)))
	}
	return groups
}

func (s slot) decode(name string, groups map[uint64]*mirror) reflect.Value {
	var value reflect.Value
	switch {
	case s.tag == 16:
		if s.data == 0 {
			if t := native(name); t != nil {
				return reflect.Zero(t)
			}
			return reflect.Value{}
		}
		value = get(s.data)
	case s.tag == 13:
		value = reflect.ValueOf(string(raw(s.data, int(s.length))))
	case s.tag == 14:
		value = reflect.ValueOf(math.Float32frombits(uint32(s.data)))
	case s.tag == 15:
		value = reflect.ValueOf(math.Float64frombits(s.data))
	case s.tag == 12:
		value = reflect.ValueOf(s.data != 0)
	case s.tag < 12:
		value = reflect.ValueOf(s.data).Convert(primitives[s.tag])
	case s.tag >= 200:
		elem := primitives[s.tag-200]
		value = reflect.New(reflect.ArrayOf(int(s.length), elem)).Elem()
		data := value.Slice(0, value.Len())
		buf := region(data, value.Len())
		copy(buf, raw(s.data, len(buf)))
	case s.tag >= 100:
		if s.data == 0 {
			value = reflect.Zero(reflect.SliceOf(primitives[s.tag-100]))
		} else {
			m := groups[s.owner]
			pos := int((s.data - s.owner) / uint64(m.elem.Size()))
			value = m.values.Slice3(pos, pos+int(s.length), pos+int(s.capacity))
		}
	default:
		panic("invalid argument tag")
	}
	if t := nativeTypes[name]; t != nil && value.Type() != t {
		value = value.Convert(t)
	}
	return value
}

func mallocCopy(b []byte) uint64 {
	p := C.malloc(C.size_t(max(1, len(b))))
	if len(b) > 0 {
		copy(unsafe.Slice((*byte)(p), len(b)), b)
	}
	return uint64(uintptr(p))
}

func (s *slot) encode(v reflect.Value, groups map[uint64]*mirror) {
	switch {
	case s.tag == 16:
		s.data = put(v)
	case s.tag == 13:
		s.length = uint64(v.Len())
		s.data = mallocCopy([]byte(v.String()))
	case s.tag == 14:
		s.data = uint64(math.Float32bits(float32(v.Float())))
	case s.tag == 15:
		s.data = math.Float64bits(v.Float())
	case s.tag == 12:
		if v.Bool() {
			s.data = 1
		}
	case s.tag < 12:
		s.data = v.Convert(primitives[10]).Uint()
	case s.tag >= 200:
		if v.Len() != int(s.length) || v.Type().Elem().Size() != primitives[s.tag-200].Size() {
			panic("array ABI mismatch")
		}
		tmp := reflect.New(v.Type()).Elem()
		tmp.Set(v)
		s.data = mallocCopy(region(tmp.Slice(0, v.Len()), v.Len()))
	case s.tag >= 100:
		if v.IsNil() {
			return
		}
		if v.Type().Elem().Size() != primitives[s.tag-100].Size() {
			panic("slice ABI mismatch")
		}
		s.length, s.capacity = uint64(v.Len()), uint64(v.Cap())
		ptr := v.Pointer()
		for _, m := range groups {
			start := m.values.Pointer()
			size := m.elem.Size()
			if m.elem == v.Type().Elem() && ptr >= start && ptr < start+uintptr(m.n)*size &&
				ptr+uintptr(v.Cap())*size <= start+uintptr(m.n)*size {
				s.owner = m.owner
				s.data = m.owner + uint64(ptr-start)
				return
			}
		}
		if v.Cap() > 0 {
			s.data = pin(v.UnsafePointer(), uint64(v.Cap())*uint64(v.Type().Elem().Size()))
			s.owner = 1
		} else {
			s.data = mallocCopy(nil)
		}
	default:
		panic("invalid result tag")
	}
}

func call(f reflect.Value, args []reflect.Value) []reflect.Value {
	sig := f.Type()
	for i, a := range args {
		var target reflect.Type
		if sig.IsVariadic() && i >= sig.NumIn()-1 {
			target = sig.In(sig.NumIn() - 1).Elem()
		} else {
			target = sig.In(i)
		}
		if !a.IsValid() {
			args[i] = reflect.Zero(target)
		} else if !a.Type().AssignableTo(target) {
			panic(fmt.Sprintf("cannot pass %s to %s", a.Type(), target))
		}
	}
	return f.Call(args)
}

// Each object argument transfers one reference to the native function.
// Its return value, if managed, transfers one back to the bridge.
func invoke(fn uintptr, args ...uint64) uint64 {
	var words [3]C.uint64_t
	for i, w := range args {
		words[i] = C.uint64_t(w)
	}
	return uint64(C.invoke(C.uintptr_t(fn), C.int(len(args)), words[0], words[1], words[2]))
}

func take(id uint64, t reflect.Type) reflect.Value {
	if id == 0 {
		return reflect.Zero(t)
	}
	v := get(id)
	gocaml_release(C.uint64_t(id))
	return v
}

func callback(name string, fn uintptr) reflect.Value {
	// OCaml has already checked the parameter list and return type. These
	// synchronous adapters accept only integer and managed arguments.
	parts := strings.Split(strings.TrimSuffix(strings.TrimPrefix(name, "func("), ")"), ")(")
	types := func(part string) (out []reflect.Type) {
		if part != "" {
			for _, s := range strings.Split(part, ",") {
				out = append(out, native(s))
			}
		}
		return
	}
	in, out := types(parts[0]), types(parts[1])
	return reflect.MakeFunc(reflect.FuncOf(in, out, false), func(args []reflect.Value) []reflect.Value {
		var w []uint64
		for _, a := range args {
			switch a.Kind() {
			case reflect.Int, reflect.Int8, reflect.Int16, reflect.Int32, reflect.Int64:
				w = append(w, uint64(a.Int()))
			case reflect.Uint, reflect.Uint8, reflect.Uint16, reflect.Uint32, reflect.Uint64, reflect.Uintptr:
				w = append(w, a.Uint())
			default:
				w = append(w, put(a))
			}
		}
		result := invoke(fn, w...)
		if len(out) == 0 {
			return nil
		}
		if len(out) > 1 {
			values := get(result).Interface().([]reflect.Value)
			gocaml_release(C.uint64_t(result))
			return values
		}
		var v reflect.Value
		switch out[0].Kind() {
		case reflect.Bool:
			v = reflect.ValueOf(result != 0)
		case reflect.Int, reflect.Int8, reflect.Int16, reflect.Int32, reflect.Int64,
			reflect.Uint, reflect.Uint8, reflect.Uint16, reflect.Uint32, reflect.Uint64, reflect.Uintptr:
			v = reflect.ValueOf(result).Convert(out[0])
		default:
			v = take(result, out[0])
		}
		return []reflect.Value{v}
	})
}

// A named slice uses the same backing storage in native and Go code.
// Recreate its value receiver on each call so that a method may reslice
// its private descriptor without changing the original receiver.
type orderAdapter struct {
	receiver reflect.Value
	methods  [5]uintptr
}

func (a orderAdapter) Len() int { return int(invoke(a.methods[0], put(a.receiver))) }
func (a orderAdapter) Less(i, j int) bool {
	return invoke(a.methods[1], put(a.receiver), uint64(i), uint64(j)) != 0
}
func (a orderAdapter) Swap(i, j int) { invoke(a.methods[2], put(a.receiver), uint64(i), uint64(j)) }

type heapAdapter struct{ orderAdapter }

func (a heapAdapter) Push(x any) {
	invoke(a.methods[3], put(a.receiver), put(reflect.ValueOf(&x).Elem()))
}
func (a heapAdapter) Pop() any {
	return take(invoke(a.methods[4], put(a.receiver)), native("any")).Interface()
}

func index(v, pos reflect.Value) reflect.Value {
	if pos.CanUint() {
		i := pos.Uint()
		if i >= uint64(v.Len()) {
			panic(fmt.Sprintf("runtime error: index out of range [%d] with length %d", i, v.Len()))
		}
		return v.Index(int(i))
	}
	i := int(pos.Int())
	if i < 0 {
		panic(fmt.Sprintf("runtime error: index out of range [%d]", i))
	}
	if i >= v.Len() {
		panic(fmt.Sprintf("runtime error: index out of range [%d] with length %d", i, v.Len()))
	}
	return v.Index(i)
}

func dispatch(key string, args []reflect.Value) []reflect.Value {
	name := key[2:]
	switch key[:2] {
	case "P:":
		return nil // synchronize package initialization with the native entry
	case "F:":
		return call(functions[key], args)
	case "F+":
		return call(args[0], args[1:])
	case "Z+":
		return []reflect.Value{reflect.ValueOf(args)}
	case "V+":
		return functions["F:"+name].CallSlice(args)
	case "P+":
		last := len(args) - 1
		p := reflect.New(args[last].Type())
		p.Elem().Set(args[last])
		args[last] = p
		return append(call(functions["F:"+name], args), p.Elem())
	case "X:":
		panic(args[0].Interface())
	case "R:":
		return []reflect.Value{functions["F:"+name]}
	case "Q:":
		return []reflect.Value{callback(name, uintptr(args[0].Uint()))}
	case "H:":
		a := orderAdapter{receiver: args[0]}
		for i, ptr := range args[1:] {
			a.methods[i] = uintptr(ptr.Uint())
		}
		if name == "container/heap.Interface" {
			return []reflect.Value{reflect.ValueOf(heapAdapter{a})}
		}
		return []reflect.Value{reflect.ValueOf(a)}
	case "A:":
		return args
	case "T:":
		box := reflect.New(native(name)).Elem()
		box.Set(args[0])
		return []reflect.Value{box}
	case "E:":
		equal := args[0].Interface() == args[1].Interface()
		return []reflect.Value{reflect.ValueOf(equal == (name == "=="))}
	case "V:":
		src := variables[key]
		dst := reflect.New(src.Type()).Elem()
		dst.Set(src)
		return []reflect.Value{dst}
	case "D:":
		return []reflect.Value{reflect.Indirect(args[0]).FieldByName(name)}
	case "M:":
		receiver := args[0]
		method := receiver.MethodByName(name)
		if !method.IsValid() && receiver.CanAddr() {
			method = receiver.Addr().MethodByName(name)
		}
		return call(method, args[1:])
	case "N:":
		if name == "copy" {
			ptr := reflect.New(args[0].Type())
			ptr.Elem().Set(args[0])
			return []reflect.Value{ptr}
		}
		return []reflect.Value{reflect.New(native(name))}
	case "G:":
		v := reflect.New(native(name)).Elem()
		for i := 0; i < len(args); i += 2 {
			v.FieldByName(args[i].String()).Set(args[i+1])
		}
		return []reflect.Value{v}
	case "Z:":
		return []reflect.Value{reflect.New(native(name)).Elem()}
	case "L:":
		return []reflect.Value{reflect.ValueOf(args[0].Len())}
	case "U:":
		return []reflect.Value{reflect.ValueOf(args[0].Cap())}
	case "K:":
		n := int(args[0].Int())
		capacity := int(args[len(args)-1].Int())
		if n < 0 {
			panic("runtime error: makeslice: len out of range")
		}
		if capacity < n {
			panic("runtime error: makeslice: cap out of range")
		}
		return []reflect.Value{reflect.MakeSlice(native(name), n, capacity)}
	case "+:":
		return []reflect.Value{reflect.Append(args[0], args[1:]...)}
	case "&:":
		return []reflect.Value{reflect.AppendSlice(args[0], args[1])}
	case "B:":
		m := reflect.MakeMapWithSize(native(name), int(args[0].Int()))
		for i := 1; i < len(args); i += 2 {
			m.SetMapIndex(args[i], args[i+1])
		}
		return []reflect.Value{m}
	case "J:":
		v := args[0].MapIndex(args[1])
		ok := v.IsValid()
		if !ok {
			v = reflect.Zero(args[0].Type().Elem())
		}
		if name == "ok" {
			return []reflect.Value{v, reflect.ValueOf(ok)}
		}
		return []reflect.Value{v}
	case "W:":
		if args[0].Kind() == reflect.Map {
			args[0].SetMapIndex(args[1], args[2])
		} else {
			index(args[0], args[1]).Set(args[2])
		}
		return nil
	case "Y:":
		args[0].SetMapIndex(args[1], reflect.Value{})
		return nil
	case "C:":
		args[0].Clear()
		return nil
	case "I:":
		return []reflect.Value{index(args[0], args[1])}
	case "S:":
		list := reflect.MakeSlice(native(name), len(args), len(args))
		for i, arg := range args {
			list.Index(i).Set(arg)
		}
		return []reflect.Value{list}
	}
	panic("unknown library operation")
}

//export gocaml_call
func gocaml_call(key *C.char, keylen C.uint64_t, argv *C.uint64_t, argc C.uint64_t, out *C.uint64_t, nout C.uint64_t) {
	defer func() {
		if reason := recover(); reason != nil {
			fmt.Fprintln(os.Stderr, "panic:", reason)
			os.Exit(2)
		}
	}()
	specs := strings.Split(C.GoStringN(key, C.int(keylen)), "\t")
	slots := unsafe.Slice((*slot)(unsafe.Pointer(argv)), int(argc))
	results := unsafe.Slice((*slot)(unsafe.Pointer(out)), int(nout))
	groups := mirrors(slots)
	args := make([]reflect.Value, len(slots))
	for i, s := range slots {
		args[i] = s.decode(specs[i+1], groups)
	}
	values := dispatch(specs[0], args)
	if len(values) != len(results) {
		panic("result arity mismatch")
	}
	for _, m := range groups {
		if m.shared {
			continue
		}
		buf := region(m.values, m.n)
		copy(raw(m.owner, len(buf)), buf)
	}
	for i, v := range values {
		results[i].encode(v, groups)
	}
}
