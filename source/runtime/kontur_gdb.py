# Kontur values in gdb as they are in Kontur: string — text, list — its elements, map — key = value,
# T? — the value or none, box — what it holds, union — the case it holds, enum — its name.
import gdb
from gdb.FrameDecorator import FrameDecorator

LIMIT = 200

try:
    gdb.execute("set host-charset UTF-8")  # (Kontur text is UTF-8: the letters, not \320\265)
except gdb.error:
    pass


def _text(ptr, n):
    n = int(n)
    if n <= 0:
        return '""'
    return ptr.cast(gdb.lookup_type("char").pointer()).lazy_string(encoding="utf-8", length=min(n, 4000))


def _name(t):
    t = t.unqualified()
    return t.name or t.strip_typedefs().tag or ""


def _source_name(name):
    if name.startswith("__kontur_v_"):
        return name[len("__kontur_v_"):]
    for prefix in ("__kontur_u_", "__kontur_n_"):
        if name.startswith(prefix):
            payload, separator, suffix = name[len(prefix):].partition("__")
            try:
                return bytes.fromhex(payload).decode("utf-8") + separator + suffix
            except (ValueError, UnicodeDecodeError):
                return name
    return name


def _source_function(name):
    if name == "k_main":
        return "main"
    if name.startswith("k__"):
        return _source_name(name[3:])
    if name.startswith("__kontur_n_"):
        code, separator, rest = name[len("__kontur_n_"):].partition("__")
        package = _source_name("__kontur_n_" + code)
        return package + ("." + _source_name(rest) if separator else "")
    package, separator, rest = name.partition("__")
    return package + "." + _source_name(rest) if separator else name


class Struct:
    def __init__(self, v):
        self.v = v

    def to_string(self):
        return _source_function(_name(self.v.type))

    def children(self):
        for field in self.v.type.strip_typedefs().fields():
            yield _source_name(field.name), self.v[field.name]


class Str:
    def __init__(self, v):
        self.v = v

    def to_string(self):
        return _text(self.v["ptr"], self.v["len"])

    def display_hint(self):
        return "string"


class Error:
    def __init__(self, v):
        self.v = v

    def to_string(self):
        if not bool(self.v["set"]):
            return "nil"
        return self.v["msg"]


class List:
    def __init__(self, v):
        self.v = v

    def to_string(self):
        return "list, %d" % int(self.v["len"])

    def children(self):
        n = min(int(self.v["len"]), LIMIT)
        for i in range(n):
            yield "[%d]" % i, self.v["data"][i]

    def display_hint(self):
        return "array"


class Map:
    def __init__(self, v):
        self.v = v

    def to_string(self):
        return "map, %d" % int(self.v["len"])

    def children(self):
        n = min(int(self.v["len"]), LIMIT)
        for i in range(n):
            e = self.v["e"][i]
            yield "k%d" % i, e["key"]
            yield "v%d" % i, e["value"]

    def display_hint(self):
        return "map"


class Opt:
    def __init__(self, v):
        self.v = v

    def to_string(self):
        if not bool(self.v["ok"]):
            return "none"
        return self.v["value"]


class Box:
    def __init__(self, v):
        self.v = v

    def to_string(self):
        p = self.v["p"]
        if int(p) == 0:
            return "box (empty)"
        return p.dereference()


class Union:
    def __init__(self, v):
        self.v = v

    def to_string(self):
        tag = int(self.v["tag"])
        if tag == 0:
            return "nil"
        x = self.v["u"]["v%d" % (tag - 1)]
        n = _name(x.type)
        short = _source_function(n)
        return short + " " + x.format_string()


class Enum:
    def __init__(self, v, prefix):
        self.v = v
        self.prefix = prefix

    def to_string(self):
        s = self.v.format_string(raw=True)
        return _source_name(s[len(self.prefix):]) if s.startswith(self.prefix) else s


def lookup(v):
    t = v.type.strip_typedefs()
    n = _name(v.type)
    if t.code == gdb.TYPE_CODE_ENUM:
        if n and t.fields() and all(f.name.startswith(n + "_") for f in t.fields()):
            return Enum(v, n + "_")
        return None
    if t.code != gdb.TYPE_CODE_STRUCT:
        return None
    if n in ("k_str", "k_String"):
        return Str(v)
    if n == "k_Error":
        return Error(v)
    if n.startswith("List_"):
        return List(v)
    if n.startswith("Map_"):
        return Map(v)
    if n.startswith("Opt_"):
        return Opt(v)
    if n.startswith("Box_"):
        return Box(v)
    names = [f.name for f in t.fields()]
    if names == ["tag", "u"]:
        return Union(v)
    if names and all(name and name.startswith(("__kontur_v_", "__kontur_u_")) for name in names):
        return Struct(v)
    return None


gdb.pretty_printers.append(lookup)


# (the compiler's own temporaries — _t1, _tx3, _r2 — not among a frame's variables; a procedure
# by its Kontur name: k__area — area, geom__area — geom.area, k_main — main)
class _SourceVariable:
    def __init__(self, variable, frame):
        self.variable = variable
        self.frame = frame

    def symbol(self):
        return _source_name(str(self.variable.symbol()))

    def value(self):
        value = self.variable.value()
        return self.frame.read_var(self.variable.symbol()) if value is None else value


class _Frame(FrameDecorator):
    def function(self):
        f = super().function()
        return _source_function(f) if isinstance(f, str) else f

    def frame_args(self):
        args = super().frame_args()
        return [_SourceVariable(v, self.inferior_frame()) for v in args] if args else args

    def frame_locals(self):
        vs = super().frame_locals()
        if not vs:
            return vs
        return [_SourceVariable(v, self.inferior_frame()) for v in vs
                if str(v.symbol()).startswith(("__kontur_v_", "__kontur_u_"))
                or not str(v.symbol()).startswith("_")]


class _Hide:
    def __init__(self):
        self.name = "kontur"
        self.priority = 100
        self.enabled = True
        gdb.frame_filters[self.name] = self

    def filter(self, frames):
        return map(_Frame, frames)


_Hide()
