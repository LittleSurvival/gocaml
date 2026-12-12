"""A small independent model of aliasing between Go slices of scalar values."""
from dataclasses import dataclass
import random


@dataclass
class Slice:
    data: list
    offset: int
    length: int
    capacity: int

    def read(self):
        return self.data[self.offset:self.offset + self.length]

    def write(self, index, items):
        assert 0 <= index and index + len(items) <= self.length
        start = self.offset + index
        self.data[start:start + len(items)] = items

    def append(self, items):
        end = self.length + len(items)
        if end > self.capacity:
            # The generated program caps a grown result at its new length.
            self.data = self.read() + items
            self.offset = 0
            self.capacity = end
            self.length = end
            return True
        pos = self.length
        self.length = end
        self.write(pos, items)
        return False

    def show(self):
        return "[" + " ".join(self.read()) + "]"


def programs(count, seed):
    rng = random.Random(seed)
    for case in range(count):
        kind = ["int", "byte", "bool"][case % 3]

        def value():
            if kind == "bool":
                return rng.choice(["true", "false"])
            return str(rng.randrange(256) if kind == "byte" else rng.randrange(-1024, 1024))

        zero = "false" if kind == "bool" else "0"
        data = [value() for _ in range(10)]
        source = ["package main", 'import "fmt"', "func main() {",
                  f"base := []{kind}{{{', '.join(data)}}}",
                  "a, b, c := base[1:5], base[2:7], base[4:8:8]"]
        views = dict(base=Slice(data, 0, 10, 10), a=Slice(data, 1, 4, 9),
                     b=Slice(data, 2, 5, 8), c=Slice(data, 4, 4, 4))
        expected = []
        for _ in range(20):
            d = rng.choice("abc")
            s = rng.choice(list(views))
            dst, src = views[d], views[s]
            op = rng.choice(["copy", "clear", "assign", "slice", "append", "spread"])
            if op == "copy" or dst.length + src.length > 64:
                n = min(dst.length, src.length)
                dst.write(0, src.read()[:n])
                source.append(f"fmt.Println(copy({d}, {s}))")
                expected.append(str(n))
            elif op == "clear":
                dst.write(0, [zero] * dst.length)
                source.append(f"clear({d})")
            elif op == "assign" and dst.length:
                index, item = rng.randrange(dst.length), value()
                dst.write(index, [item])
                source.append(f"{d}[{index}] = {item}")
            elif op == "slice":
                lo, hi, end = sorted(rng.choices(range(src.capacity + 1), k=3))
                views[d] = Slice(src.data, src.offset + lo, hi - lo, end - lo)
                source.append(f"{d} = {s}[{lo}:{hi}:{end}]")
            else:
                if op == "spread":
                    items, arg = src.read(), s + "..."
                else:
                    items = [value() for _ in range(rng.randint(1, 3))]
                    arg = ", ".join(items)
                source.append(f"{d} = append({d}, {arg})")
                if dst.append(items):
                    source.append(f"{d} = {d}[:len({d}):len({d})]")
            source.append("fmt.Println(base, a, b, c)")
            expected.append(" ".join(view.show() for view in views.values()))
        source.append("}")
        yield (f"slice-fuzz/{seed}/{case}-{kind}", ("\n".join(source) + "\n").encode(),
               ("\n".join(expected) + "\n").encode())
