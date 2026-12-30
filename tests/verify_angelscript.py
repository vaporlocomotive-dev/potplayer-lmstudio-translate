#!/usr/bin/env python3
"""Static and behavioral verification suite for 'SubtitleTranslate - LM Studio.as'.

Uses Python 3 standard library only. Parses the real AngelScript source file,
validates static invariants (encoding, CRLF, forbidden APIs, zero string
indexing, balanced delimiters, PotPlayer callbacks, HTTP/security invariants,
README config sync), transpiles the AST directly to Python with a byte-exact
PotPlayer AngelScript runtime, and executes comprehensive behavioral tests.
"""

from __future__ import annotations

import json
import locale
import math
import os
import re
import sys
import time
import urllib.parse
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable


REPO_ROOT = Path(__file__).resolve().parent.parent
AS_PATH = REPO_ROOT / "SubtitleTranslate - LM Studio.as"
README_EN_PATH = REPO_ROOT / "README.md"
README_KO_PATH = REPO_ROOT / "README.ko.md"
API_TXT = Path(os.environ.get("POTPLAYER_API_TXT", r"C:\Program Files\DAUM\PotPlayer\Extension\api.txt"))


# =============================================================================
# 1. AngelScript Lexer
# =============================================================================

KEYWORDS = {
    "void", "bool", "int", "double", "uintptr", "string", "array",
    "JsonValue", "JsonReader",
    "if", "else", "while", "for", "return", "break", "continue",
    "true", "false", "in", "out", "inout",
}

MULTI_OPS = {"==", "!=", "<=", ">=", "&&", "||", "++", "--", "+=", "*="}
SINGLE_OPS = set("{}()[];,.:?=!<>+-*/%&")


@dataclass(frozen=True)
class Token:
    kind: str       # IDENT, KW, INT, FLOAT, STR, OP, EOF
    value: Any      # str | int | float | bytes
    raw: str        # original source slice
    line: int
    col: int


def _decode_as_string_literal(raw_inner: str, line: int, col: int) -> bytes:
    """Decode an AngelScript double-quoted string literal to raw UTF-8 bytes."""
    out = bytearray()
    i = 0
    n = len(raw_inner)
    while i < n:
        ch = raw_inner[i]
        if ch != "\\":
            out.extend(ch.encode("utf-8"))
            i += 1
            continue
        if i + 1 >= n:
            raise SyntaxError(f"Unterminated escape at line {line}:{col}")
        esc = raw_inner[i + 1]
        if esc == "\\":
            out.append(0x5C)
            i += 2
        elif esc == '"':
            out.append(0x22)
            i += 2
        elif esc == "'":
            out.append(0x27)
            i += 2
        elif esc == "n":
            out.append(0x0A)
            i += 2
        elif esc == "r":
            out.append(0x0D)
            i += 2
        elif esc == "t":
            out.append(0x09)
            i += 2
        elif esc == "0":
            out.append(0x00)
            i += 2
        elif esc == "x":
            if i + 3 >= n:
                raise SyntaxError(f"Short \\x escape at line {line}:{col}")
            hex_digits = raw_inner[i + 2:i + 4]
            if not re.fullmatch(r"[0-9A-Fa-f]{2}", hex_digits):
                raise SyntaxError(f"Invalid \\x{hex_digits} escape at line {line}:{col}")
            out.append(int(hex_digits, 16))
            i += 4
        else:
            raise SyntaxError(f"Unsupported escape \\{esc} at line {line}:{col}")
    return bytes(out)


def tokenize(source: str) -> list[Token]:
    tokens: list[Token] = []
    i = 0
    n = len(source)
    line = 1
    col = 1

    while i < n:
        ch = source[i]

        # Whitespace
        if ch in " \t\r\n":
            if ch == "\n":
                line += 1
                col = 1
            else:
                col += 1
            i += 1
            continue

        # Line comment
        if ch == "/" and i + 1 < n and source[i + 1] == "/":
            i += 2
            col += 2
            while i < n and source[i] != "\n":
                i += 1
                col += 1
            continue

        # Block comment
        if ch == "/" and i + 1 < n and source[i + 1] == "*":
            start_line, start_col = line, col
            i += 2
            col += 2
            closed = False
            while i + 1 < n:
                if source[i] == "*" and source[i + 1] == "/":
                    i += 2
                    col += 2
                    closed = True
                    break
                if source[i] == "\n":
                    line += 1
                    col = 1
                else:
                    col += 1
                i += 1
            if not closed:
                raise SyntaxError(f"Unterminated block comment at line {start_line}:{start_col}")
            continue

        # String literal
        if ch == '"':
            start_line, start_col = line, col
            start = i
            i += 1
            col += 1
            raw_chars: list[str] = []
            closed = False
            while i < n:
                c = source[i]
                if c == "\n":
                    raise SyntaxError(f"Unterminated string literal at line {start_line}:{start_col}")
                if c == "\\":
                    if i + 1 >= n:
                        raise SyntaxError(f"Unterminated string escape at line {start_line}:{start_col}")
                    raw_chars.append(c)
                    raw_chars.append(source[i + 1])
                    i += 2
                    col += 2
                    continue
                if c == '"':
                    i += 1
                    col += 1
                    closed = True
                    break
                raw_chars.append(c)
                i += 1
                col += 1
            if not closed:
                raise SyntaxError(f"Unterminated string literal at line {start_line}:{start_col}")
            raw_inner = "".join(raw_chars)
            decoded = _decode_as_string_literal(raw_inner, start_line, start_col)
            tokens.append(Token("STR", decoded, source[start:i], start_line, start_col))
            continue

        # Number literal
        if ch.isdigit():
            start_col = col
            start = i
            is_float = False
            while i < n and source[i].isdigit():
                i += 1
                col += 1
            if i < n and source[i] == "." and i + 1 < n and source[i + 1].isdigit():
                is_float = True
                i += 1
                col += 1
                while i < n and source[i].isdigit():
                    i += 1
                    col += 1
            raw = source[start:i]
            if is_float:
                tokens.append(Token("FLOAT", float(raw), raw, line, start_col))
            else:
                tokens.append(Token("INT", int(raw), raw, line, start_col))
            continue

        # Identifier / keyword
        if ch.isalpha() or ch == "_":
            start_col = col
            start = i
            while i < n and (source[i].isalnum() or source[i] == "_"):
                i += 1
                col += 1
            raw = source[start:i]
            kind = "KW" if raw in KEYWORDS else "IDENT"
            tokens.append(Token(kind, raw, raw, line, start_col))
            continue

        # Multi-char operators
        if i + 1 < n and source[i:i + 2] in MULTI_OPS:
            op = source[i:i + 2]
            tokens.append(Token("OP", op, op, line, col))
            i += 2
            col += 2
            continue

        # Single-char operators
        if ch in SINGLE_OPS:
            tokens.append(Token("OP", ch, ch, line, col))
            i += 1
            col += 1
            continue

        raise SyntaxError(f"Unexpected character {ch!r} at line {line}:{col}")

    tokens.append(Token("EOF", "", "", line, col))
    return tokens


# =============================================================================
# 2. AngelScript AST & Recursive-Descent Parser
# =============================================================================

@dataclass
class Param:
    type_name: str
    ref_mode: str  # "", "in", "out", "inout"
    name: str
    default_expr: Any  # Expr | None


@dataclass
class GlobalVar:
    type_name: str
    name: str
    init_expr: Any
    line: int


@dataclass
class FuncDef:
    ret_type: str
    name: str
    params: list[Param]
    body: "Block"
    line: int


@dataclass
class Block:
    stmts: list[Any]


@dataclass
class VarDecl:
    type_name: str
    decls: list[tuple[str, Any]]  # [(name, init_expr_or_None), ...]


@dataclass
class IfStmt:
    cond: Any
    then_branch: Any
    else_branch: Any


@dataclass
class WhileStmt:
    cond: Any
    body: Any


@dataclass
class ForStmt:
    init: Any
    cond: Any
    step: Any
    body: Any


@dataclass
class ReturnStmt:
    expr: Any


@dataclass
class BreakStmt:
    pass


@dataclass
class ContinueStmt:
    pass


@dataclass
class ExprStmt:
    expr: Any


@dataclass
class LitInt:
    value: int


@dataclass
class LitFloat:
    value: float


@dataclass
class LitBool:
    value: bool


@dataclass
class LitStr:
    value: bytes
    raw: str


@dataclass
class ArrayLit:
    items: list[Any]


@dataclass
class Ident:
    name: str
    line: int


@dataclass
class UnaryOp:
    op: str
    expr: Any


@dataclass
class BinaryOp:
    op: str
    left: Any
    right: Any


@dataclass
class TernaryOp:
    cond: Any
    then_expr: Any
    else_expr: Any


@dataclass
class AssignOp:
    op: str  # "=", "+=", "*="
    target: Any
    value: Any


@dataclass
class PostOp:
    op: str  # "++", "--"
    target: Any


@dataclass
class CallExpr:
    name: str
    args: list[Any]
    line: int


@dataclass
class MethodCallExpr:
    obj: Any
    method: str
    args: list[Any]
    line: int


@dataclass
class IndexExpr:
    obj: Any
    index: Any
    line: int


TYPE_STARTERS = {"void", "bool", "int", "double", "uintptr", "string", "array", "JsonValue", "JsonReader"}


class Parser:
    def __init__(self, tokens: list[Token]):
        self.tokens = tokens
        self.pos = 0

    def peek(self, offset: int = 0) -> Token:
        idx = self.pos + offset
        return self.tokens[idx] if idx < len(self.tokens) else self.tokens[-1]

    def match(self, kind: str, value: Any = None) -> Token | None:
        tok = self.peek()
        if tok.kind == kind and (value is None or tok.value == value):
            self.pos += 1
            return tok
        return None

    def expect(self, kind: str, value: Any = None) -> Token:
        tok = self.peek()
        if tok.kind != kind or (value is not None and tok.value != value):
            raise SyntaxError(
                f"Expected {kind} {value!r}, got {tok.kind} {tok.value!r} at line {tok.line}:{tok.col}"
            )
        self.pos += 1
        return tok

    def is_type_start(self) -> bool:
        tok = self.peek()
        return tok.kind == "KW" and tok.value in TYPE_STARTERS

    def parse_type(self) -> str:
        tok = self.expect("KW")
        if tok.value == "array":
            self.expect("OP", "<")
            inner = self.parse_type()
            self.expect("OP", ">")
            return f"array<{inner}>"
        if tok.value not in TYPE_STARTERS:
            raise SyntaxError(f"Expected type, got {tok.value!r} at line {tok.line}:{tok.col}")
        return tok.value

    def parse_program(self) -> tuple[list[GlobalVar], list[FuncDef]]:
        globals_list: list[GlobalVar] = []
        funcs_list: list[FuncDef] = []
        while self.peek().kind != "EOF":
            start_line = self.peek().line
            tname = self.parse_type()
            name_tok = self.expect("IDENT")
            if self.match("OP", "("):
                params = self.parse_params()
                self.expect("OP", ")")
                body = self.parse_block()
                funcs_list.append(FuncDef(tname, name_tok.value, params, body, start_line))
            else:
                init_expr = None
                if self.match("OP", "="):
                    if self.peek().kind == "OP" and self.peek().value == "{":
                        init_expr = self.parse_array_lit()
                    else:
                        init_expr = self.parse_expr()
                self.expect("OP", ";")
                globals_list.append(GlobalVar(tname, name_tok.value, init_expr, start_line))
        return globals_list, funcs_list

    def parse_params(self) -> list[Param]:
        params: list[Param] = []
        if self.peek().kind == "OP" and self.peek().value == ")":
            return params
        while True:
            tname = self.parse_type()
            ref_mode = ""
            if self.match("OP", "&"):
                ref_tok = self.expect("KW")
                if ref_tok.value not in ("in", "out", "inout"):
                    raise SyntaxError(f"Invalid ref modifier {ref_tok.value!r} at line {ref_tok.line}")
                ref_mode = ref_tok.value
            pname = self.expect("IDENT").value
            default_expr = None
            if self.match("OP", "="):
                default_expr = self.parse_expr()
            params.append(Param(tname, ref_mode, pname, default_expr))
            if not self.match("OP", ","):
                break
        return params

    def parse_array_lit(self) -> ArrayLit:
        self.expect("OP", "{")
        items: list[Any] = []
        if not (self.peek().kind == "OP" and self.peek().value == "}"):
            while True:
                items.append(self.parse_expr())
                if not self.match("OP", ","):
                    break
                if self.peek().kind == "OP" and self.peek().value == "}":
                    break
        self.expect("OP", "}")
        return ArrayLit(items)

    def parse_block(self) -> Block:
        self.expect("OP", "{")
        stmts: list[Any] = []
        while not (self.peek().kind == "OP" and self.peek().value == "}"):
            if self.peek().kind == "EOF":
                raise SyntaxError("Unexpected EOF inside block")
            stmts.append(self.parse_stmt())
        self.expect("OP", "}")
        return Block(stmts)

    def parse_stmt(self) -> Any:
        tok = self.peek()
        if tok.kind == "OP" and tok.value == "{":
            return self.parse_block()
        if tok.kind == "KW" and tok.value == "if":
            self.pos += 1
            self.expect("OP", "(")
            cond = self.parse_expr()
            self.expect("OP", ")")
            then_b = self.parse_stmt()
            else_b = None
            if self.match("KW", "else"):
                else_b = self.parse_stmt()
            return IfStmt(cond, then_b, else_b)
        if tok.kind == "KW" and tok.value == "while":
            self.pos += 1
            self.expect("OP", "(")
            cond = self.parse_expr()
            self.expect("OP", ")")
            body = self.parse_stmt()
            return WhileStmt(cond, body)
        if tok.kind == "KW" and tok.value == "for":
            self.pos += 1
            self.expect("OP", "(")
            init = None
            if not (self.peek().kind == "OP" and self.peek().value == ";"):
                if self.is_type_start():
                    init = self.parse_var_decl(consume_semi=False)
                else:
                    init = ExprStmt(self.parse_expr())
            self.expect("OP", ";")
            cond = None
            if not (self.peek().kind == "OP" and self.peek().value == ";"):
                cond = self.parse_expr()
            self.expect("OP", ";")
            step = None
            if not (self.peek().kind == "OP" and self.peek().value == ")"):
                step = self.parse_expr()
            self.expect("OP", ")")
            body = self.parse_stmt()
            return ForStmt(init, cond, step, body)
        if tok.kind == "KW" and tok.value == "return":
            self.pos += 1
            expr = None
            if not (self.peek().kind == "OP" and self.peek().value == ";"):
                expr = self.parse_expr()
            self.expect("OP", ";")
            return ReturnStmt(expr)
        if tok.kind == "KW" and tok.value == "break":
            self.pos += 1
            self.expect("OP", ";")
            return BreakStmt()
        if tok.kind == "KW" and tok.value == "continue":
            self.pos += 1
            self.expect("OP", ";")
            return ContinueStmt()
        if self.is_type_start():
            return self.parse_var_decl(consume_semi=True)
        expr = self.parse_expr()
        self.expect("OP", ";")
        return ExprStmt(expr)

    def parse_var_decl(self, consume_semi: bool) -> VarDecl:
        tname = self.parse_type()
        decls: list[tuple[str, Any]] = []
        while True:
            vname = self.expect("IDENT").value
            init = None
            if self.match("OP", "="):
                if self.peek().kind == "OP" and self.peek().value == "{":
                    init = self.parse_array_lit()
                else:
                    init = self.parse_expr()
            decls.append((vname, init))
            if not self.match("OP", ","):
                break
        if consume_semi:
            self.expect("OP", ";")
        return VarDecl(tname, decls)

    def parse_expr(self) -> Any:
        return self.parse_assign()

    def parse_assign(self) -> Any:
        left = self.parse_ternary()
        tok = self.peek()
        if tok.kind == "OP" and tok.value in ("=", "+=", "*="):
            self.pos += 1
            right = self.parse_assign()
            return AssignOp(tok.value, left, right)
        return left

    def parse_ternary(self) -> Any:
        cond = self.parse_or()
        if self.match("OP", "?"):
            then_e = self.parse_expr()
            self.expect("OP", ":")
            else_e = self.parse_ternary()
            return TernaryOp(cond, then_e, else_e)
        return cond

    def parse_or(self) -> Any:
        left = self.parse_and()
        while self.match("OP", "||"):
            right = self.parse_and()
            left = BinaryOp("||", left, right)
        return left

    def parse_and(self) -> Any:
        left = self.parse_eq()
        while self.match("OP", "&&"):
            right = self.parse_eq()
            left = BinaryOp("&&", left, right)
        return left

    def parse_eq(self) -> Any:
        left = self.parse_rel()
        while True:
            tok = self.peek()
            if tok.kind == "OP" and tok.value in ("==", "!="):
                self.pos += 1
                left = BinaryOp(tok.value, left, self.parse_rel())
            else:
                break
        return left

    def parse_rel(self) -> Any:
        left = self.parse_add()
        while True:
            tok = self.peek()
            if tok.kind == "OP" and tok.value in ("<", "<=", ">", ">="):
                self.pos += 1
                left = BinaryOp(tok.value, left, self.parse_add())
            else:
                break
        return left

    def parse_add(self) -> Any:
        left = self.parse_mul()
        while True:
            tok = self.peek()
            if tok.kind == "OP" and tok.value in ("+", "-"):
                self.pos += 1
                left = BinaryOp(tok.value, left, self.parse_mul())
            else:
                break
        return left

    def parse_mul(self) -> Any:
        left = self.parse_unary()
        while True:
            tok = self.peek()
            if tok.kind == "OP" and tok.value in ("*", "/", "%"):
                self.pos += 1
                left = BinaryOp(tok.value, left, self.parse_unary())
            else:
                break
        return left

    def parse_unary(self) -> Any:
        tok = self.peek()
        if tok.kind == "OP" and tok.value in ("!", "-"):
            self.pos += 1
            return UnaryOp(tok.value, self.parse_unary())
        return self.parse_postfix()

    def parse_postfix(self) -> Any:
        expr = self.parse_primary()
        while True:
            tok = self.peek()
            if tok.kind == "OP" and tok.value == ".":
                self.pos += 1
                m_tok = self.expect("IDENT")
                self.expect("OP", "(")
                args = self.parse_args()
                self.expect("OP", ")")
                expr = MethodCallExpr(expr, m_tok.value, args, m_tok.line)
            elif tok.kind == "OP" and tok.value == "[":
                line = tok.line
                self.pos += 1
                idx = self.parse_expr()
                self.expect("OP", "]")
                expr = IndexExpr(expr, idx, line)
            elif tok.kind == "OP" and tok.value in ("++", "--"):
                self.pos += 1
                expr = PostOp(tok.value, expr)
            else:
                break
        return expr

    def parse_args(self) -> list[Any]:
        args: list[Any] = []
        if self.peek().kind == "OP" and self.peek().value == ")":
            return args
        while True:
            args.append(self.parse_expr())
            if not self.match("OP", ","):
                break
        return args

    def parse_primary(self) -> Any:
        tok = self.peek()
        if tok.kind == "INT":
            self.pos += 1
            return LitInt(tok.value)
        if tok.kind == "FLOAT":
            self.pos += 1
            return LitFloat(tok.value)
        if tok.kind == "KW" and tok.value in ("true", "false"):
            self.pos += 1
            return LitBool(tok.value == "true")
        if tok.kind == "STR":
            self.pos += 1
            return LitStr(tok.value, tok.raw)
        if tok.kind == "IDENT":
            self.pos += 1
            if self.match("OP", "("):
                args = self.parse_args()
                self.expect("OP", ")")
                return CallExpr(tok.value, args, tok.line)
            return Ident(tok.value, tok.line)
        if tok.kind == "OP" and tok.value == "(":
            self.pos += 1
            expr = self.parse_expr()
            self.expect("OP", ")")
            return expr
        raise SyntaxError(f"Unexpected token {tok.kind} {tok.value!r} at line {tok.line}:{tok.col}")


# =============================================================================
# 3. Byte-Exact PotPlayer AngelScript Runtime
# =============================================================================

_ASCII_WS = b" \t\r\n\v\f"


class Box:
    """Mutable reference box for primitive &out / &inout parameters."""
    __slots__ = ("v",)

    def __init__(self, v: Any = 0):
        self.v = v


class ASString:
    """Byte-oriented mutable AngelScript string (matching PotPlayer std::string)."""
    __slots__ = ("_buf",)

    def __init__(self, initial: bytes | bytearray | str | "ASString" = b""):
        if isinstance(initial, ASString):
            self._buf = bytearray(initial._buf)
        elif isinstance(initial, bytearray):
            self._buf = bytearray(initial)
        elif isinstance(initial, bytes):
            self._buf = bytearray(initial)
        elif isinstance(initial, str):
            self._buf = bytearray(initial.encode("utf-8"))
        else:
            raise TypeError(f"Cannot convert {type(initial)} to ASString")

    @staticmethod
    def from_val(v: Any) -> "ASString":
        return ASString(v)

    def copy(self) -> "ASString":
        return ASString(self._buf)

    def set(self, other: Any) -> "ASString":
        if isinstance(other, ASString):
            self._buf[:] = other._buf
        elif isinstance(other, (bytes, bytearray)):
            self._buf[:] = other
        elif isinstance(other, str):
            self._buf[:] = other.encode("utf-8")
        else:
            raise TypeError(f"Cannot assign {type(other)} to ASString")
        return self

    def length(self) -> int:
        return len(self._buf)

    def empty(self) -> bool:
        return len(self._buf) == 0

    def substr(self, pos: int = 0, count: int = -1) -> "ASString":
        n = len(self._buf)
        if pos < 0 or pos >= n:
            return ASString(b"")
        if count < 0:
            return ASString(self._buf[pos:])
        if count == 0:
            return ASString(b"")
        return ASString(self._buf[pos:pos + count])

    def find(self, needle: "ASString", pos: int = 0) -> int:
        if pos < 0 or pos > len(self._buf):
            return -1
        return self._buf.find(needle._buf, pos)

    def Trim(self, chars: "ASString | str | bytes" = b"") -> "ASString":
        # Match real PotPlayer64.dll string.Trim() semantics: default "" strips ONLY ASCII space (0x20).
        if isinstance(chars, ASString):
            strip_bytes = bytes(chars._buf)
        elif isinstance(chars, str):
            strip_bytes = chars.encode("utf-8")
        else:
            strip_bytes = bytes(chars)
        target = b" " if len(strip_bytes) == 0 else strip_bytes
        self._buf[:] = self._buf.strip(target)
        return ASString(self._buf)

    def replace(self, old: "ASString", new: "ASString") -> int:
        if len(old._buf) == 0:
            return 0
        count = self._buf.count(old._buf)
        if count > 0:
            self._buf[:] = self._buf.replace(old._buf, new._buf)
        return count

    def Right(self, count: int) -> "ASString":
        if count <= 0:
            return ASString(b"")
        return ASString(self._buf[-count:])

    def to_bytes(self) -> bytes:
        return bytes(self._buf)

    def to_str(self) -> str:
        return self._buf.decode("utf-8")

    def __add__(self, other: "ASString") -> "ASString":
        res = bytearray(self._buf)
        res.extend(other._buf)
        return ASString(res)

    def __iadd__(self, other: "ASString") -> "ASString":
        self._buf.extend(other._buf)
        return self

    def __eq__(self, other: object) -> bool:
        if isinstance(other, ASString):
            return self._buf == other._buf
        if isinstance(other, bytes):
            return bytes(self._buf) == other
        if isinstance(other, str):
            return self._buf == other.encode("utf-8")
        return False

    def __ne__(self, other: object) -> bool:
        return not self.__eq__(other)

    def __repr__(self) -> str:
        return f"ASString({bytes(self._buf)!r})"


class ASArray:
    """AngelScript array<string> container."""
    __slots__ = ("_items",)

    def __init__(self, items: list[ASString] | None = None):
        self._items: list[ASString] = [ASString.from_val(x) for x in (items or [])]

    def copy(self) -> "ASArray":
        return ASArray([x.copy() for x in self._items])

    def size(self) -> int:
        return len(self._items)

    def insertLast(self, item: ASString) -> None:
        self._items.append(ASString.from_val(item))

    def removeAt(self, index: int) -> None:
        del self._items[index]

    def erase(self, index: int) -> None:
        del self._items[index]

    def __getitem__(self, index: int) -> ASString:
        return self._items[index]

    def __setitem__(self, index: int, value: ASString) -> None:
        self._items[index] = ASString.from_val(value)

    def to_list(self) -> list[str]:
        return [x.to_str() for x in self._items]


class ASIntArray:
    """AngelScript array<int> container."""
    __slots__ = ("_items",)

    def __init__(self, items: list[int] | None = None):
        self._items: list[int] = [int(x) for x in (items or [])]

    def copy(self) -> "ASIntArray":
        return ASIntArray(list(self._items))

    def size(self) -> int:
        return len(self._items)

    def insertLast(self, item: int) -> None:
        self._items.append(int(item))

    def removeAt(self, index: int) -> None:
        del self._items[index]

    def erase(self, index: int) -> None:
        del self._items[index]

    def __getitem__(self, index: int) -> int:
        return self._items[index]

    def __setitem__(self, index: int, value: int) -> None:
        self._items[index] = int(value)

    def to_list(self) -> list[int]:
        return list(self._items)


_INT32_MIN = -2147483648
_INT32_MAX = 2147483647
_UINT32_MAX = 4294967295
_INT64_MIN = -9223372036854775808
_INT64_MAX = 9223372036854775807
_UINT64_MAX = 18446744073709551615


class JsonValue:
    """PotPlayer AngelScript JsonValue wrapper (aligned with live jsoncpp semantics)."""
    __slots__ = ("_val",)

    def __init__(self, val: Any = None):
        self._val = val

    def isNull(self) -> bool:
        return self._val is None

    def isBool(self) -> bool:
        return isinstance(self._val, bool)

    def isObject(self) -> bool:
        return isinstance(self._val, dict)

    def isArray(self) -> bool:
        return isinstance(self._val, list)

    def isString(self) -> bool:
        return isinstance(self._val, str)

    def isInt(self) -> bool:
        return (
            isinstance(self._val, int)
            and not isinstance(self._val, bool)
            and _INT32_MIN <= self._val <= _INT32_MAX
        )

    def isUInt(self) -> bool:
        return (
            isinstance(self._val, int)
            and not isinstance(self._val, bool)
            and 0 <= self._val <= _UINT32_MAX
        )

    def isInt64(self) -> bool:
        return (
            isinstance(self._val, int)
            and not isinstance(self._val, bool)
            and _INT64_MIN <= self._val <= _INT64_MAX
        )

    def isUInt64(self) -> bool:
        return (
            isinstance(self._val, int)
            and not isinstance(self._val, bool)
            and 0 <= self._val <= _UINT64_MAX
        )

    def isFloat(self) -> bool:
        return isinstance(self._val, (int, float)) and not isinstance(self._val, bool)

    def isDouble(self) -> bool:
        return isinstance(self._val, (int, float)) and not isinstance(self._val, bool)

    def isNumeric(self) -> bool:
        return isinstance(self._val, (int, float)) and not isinstance(self._val, bool)

    def isIntegral(self) -> bool:
        return isinstance(self._val, int) and not isinstance(self._val, bool)

    def canString(self) -> bool:
        return self._val is None or isinstance(self._val, (str, bool, int, float))

    def asString(self) -> ASString:
        if isinstance(self._val, str):
            return ASString(self._val.encode("utf-8"))
        if isinstance(self._val, bool):
            return ASString(b"true" if self._val else b"false")
        if isinstance(self._val, (int, float)):
            return ASString(str(self._val).encode("ascii"))
        return ASString(b"")

    def asInt(self) -> int:
        if isinstance(self._val, int) and not isinstance(self._val, bool):
            if not (_INT32_MIN <= self._val <= _INT32_MAX):
                raise OverflowError(f"JsonValue.asInt() out of 32-bit range: {self._val}")
            return self._val
        return 0

    def asUInt(self) -> int:
        if isinstance(self._val, int) and not isinstance(self._val, bool):
            if not (0 <= self._val <= _UINT32_MAX):
                raise OverflowError(f"JsonValue.asUInt() out of uint32 range: {self._val}")
            return self._val
        return 0

    def asInt64(self) -> int:
        if isinstance(self._val, int) and not isinstance(self._val, bool):
            if not (_INT64_MIN <= self._val <= _INT64_MAX):
                raise OverflowError(f"JsonValue.asInt64() out of 64-bit range: {self._val}")
            return self._val
        return 0

    def asUInt64(self) -> int:
        if isinstance(self._val, int) and not isinstance(self._val, bool):
            if not (0 <= self._val <= _UINT64_MAX):
                raise OverflowError(f"JsonValue.asUInt64() out of uint64 range: {self._val}")
            return self._val
        return 0

    def asFloat(self) -> float:
        if isinstance(self._val, (int, float)) and not isinstance(self._val, bool):
            return float(self._val)
        return 0.0

    def asDouble(self) -> float:
        if isinstance(self._val, (int, float)) and not isinstance(self._val, bool):
            return float(self._val)
        return 0.0

    def asBool(self) -> bool:
        return bool(self._val)

    def size(self) -> int:
        if isinstance(self._val, (list, dict)):
            return len(self._val)
        return 0

    def getKeys(self) -> ASArray:
        if isinstance(self._val, dict):
            return ASArray([ASString(k.encode("utf-8")) for k in self._val.keys()])
        return ASArray()

    def __getitem__(self, key: Any) -> "JsonValue":
        if self._val is None:
            return JsonValue(None)
        if isinstance(key, (ASString, str)):
            if not isinstance(self._val, dict):
                raise AssertionError(
                    f"JsonValue string indexing on non-object ({type(self._val).__name__})"
                )
            k = key.to_str() if isinstance(key, ASString) else key
            if k in self._val:
                return JsonValue(self._val[k])
            return JsonValue(None)
        if isinstance(key, int) and not isinstance(key, bool):
            if not isinstance(self._val, list):
                raise AssertionError(
                    f"JsonValue int indexing on non-array ({type(self._val).__name__})"
                )
            if 0 <= key < len(self._val):
                return JsonValue(self._val[key])
            return JsonValue(None)
        raise AssertionError(f"JsonValue invalid index type: {type(key).__name__}")


def _reject_json_constant(token: str) -> Any:
    raise ValueError(f"Invalid JSON constant: {token}")


class JsonReader:
    def parse(self, text: ASString, out_root: JsonValue) -> bool:
        try:
            raw = text.to_bytes().decode("utf-8")
            parsed = json.loads(raw, parse_constant=_reject_json_constant)
        except (UnicodeDecodeError, ValueError, RecursionError):
            out_root._val = None
            return False
        out_root._val = parsed
        return True


def _format_int(val: int) -> ASString:
    return ASString(str(int(val)).encode("ascii"))


def _as_format_uint(val: int, options: "ASString | str" = "", width: int = 0) -> ASString:
    opts = options.to_str() if isinstance(options, ASString) else str(options)
    uval = int(val) & _UINT64_MAX
    if "H" in opts:
        text = format(uval, "X")
    elif "h" in opts:
        text = format(uval, "x")
    else:
        text = str(uval)
    w = int(width)
    if w > len(text):
        pad_ch = "0" if "0" in opts else " "
        if "l" in opts:
            text = text + (" " * (w - len(text)))
        else:
            text = (pad_ch * (w - len(text))) + text
    return ASString(text.encode("ascii"))


def _as_div(a: int | float, b: int | float) -> int | float:
    if isinstance(a, float) or isinstance(b, float):
        return a / b
    ia, ib = int(a), int(b)
    q = abs(ia) // abs(ib)
    return -q if (ia < 0) ^ (ib < 0) else q


def _as_mod(a: int | float, b: int | float) -> int | float:
    if isinstance(a, float) or isinstance(b, float):
        return math.fmod(a, b)
    ia, ib = int(a), int(b)
    r = abs(ia) % abs(ib)
    return -r if ia < 0 else r


class HostMock:
    """Mockable PotPlayer Host* callbacks with HTTP handle leak detection."""

    def __init__(self):
        self.reset()

    def reset(self) -> None:
        self.requests: list[dict[str, Any]] = []
        self.responses: list[tuple[int, bytes | str] | None] = []
        self.open_handles: dict[int, tuple[int, bytes]] = {}
        self.next_handle = 1
        self.timeouts: list[int] = []
        self.console_opened = 0

    def queue_response(self, status: int, body: bytes | str) -> None:
        self.responses.append((status, body))

    def queue_open_failure(self) -> None:
        self.responses.append(None)

    def HostIncTimeOut(self, ms: int) -> None:
        self.timeouts.append(int(ms))

    def HostOpenConsole(self) -> None:
        self.console_opened += 1

    def HostUrlEncode(self, text: ASString) -> ASString:
        return ASString(
            urllib.parse.quote_from_bytes(
                text.to_bytes(),
                safe=b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~",
            ).encode("ascii")
        )

    def HostOpenHTTP(
        self,
        url: ASString,
        user_agent: ASString,
        header: ASString,
        post_data: ASString,
        no_cookie: bool = False,
    ) -> int:
        self.requests.append({
            "url": url.to_str(),
            "user_agent": user_agent.to_str(),
            "header": header.to_str(),
            "post_data": post_data.to_str(),
            "no_cookie": bool(no_cookie),
        })
        if not self.responses:
            return 0
        resp = self.responses.pop(0)
        if resp is None:
            return 0
        status, body = resp
        body_bytes = body if isinstance(body, bytes) else body.encode("utf-8")
        handle = self.next_handle
        self.next_handle += 1
        self.open_handles[handle] = (status, body_bytes)
        return handle

    def HostGetContentHTTP(self, handle: int) -> ASString:
        _, body_bytes = self.open_handles[handle]
        return ASString(body_bytes)

    def HostGetStatusHTTP(self, handle: int) -> int:
        status, _ = self.open_handles[handle]
        return status

    def HostCloseHTTP(self, handle: int) -> None:
        if handle not in self.open_handles:
            raise AssertionError(f"HostCloseHTTP called on invalid/already-closed handle {handle}")
        del self.open_handles[handle]


# =============================================================================
# 4. AngelScript AST -> Python Transpiler
# =============================================================================

PRIMITIVE_TYPES = {"int", "double", "bool", "uintptr"}


class Transpiler:
    def __init__(self, globals_list: list[GlobalVar], funcs_list: list[FuncDef]):
        self.globals_list = globals_list
        self.funcs_list = funcs_list
        self.global_types: dict[str, str] = {g.name: g.type_name for g in globals_list}
        self.func_sigs: dict[str, FuncDef] = {f.name: f for f in funcs_list}
        self._counter = 0

    def _fresh(self, prefix: str) -> str:
        self._counter += 1
        return f"_{prefix}_{self._counter}"

    def _default_expr_py(self, tname: str) -> str:
        if tname == "string":
            return "ASString()"
        if tname == "array<string>":
            return "ASArray()"
        if tname == "array<int>":
            return "ASIntArray()"
        if tname == "int" or tname == "uintptr":
            return "0"
        if tname == "double":
            return "0.0"
        if tname == "bool":
            return "False"
        if tname == "JsonValue":
            return "JsonValue()"
        if tname == "JsonReader":
            return "JsonReader()"
        raise ValueError(f"Unknown type {tname}")

    def _collect_boxed_locals(self, func: FuncDef) -> set[str]:
        """Find primitive local/param names passed to &out or &inout params."""
        boxed: set[str] = set()
        for p in func.params:
            if p.ref_mode in ("out", "inout") and p.type_name in PRIMITIVE_TYPES:
                boxed.add(p.name)

        def walk(node: Any) -> None:
            if node is None:
                return
            if isinstance(node, Block):
                for s in node.stmts:
                    walk(s)
            elif isinstance(node, VarDecl):
                for _, init in node.decls:
                    walk(init)
            elif isinstance(node, IfStmt):
                walk(node.cond)
                walk(node.then_branch)
                walk(node.else_branch)
            elif isinstance(node, WhileStmt):
                walk(node.cond)
                walk(node.body)
            elif isinstance(node, ForStmt):
                walk(node.init)
                walk(node.cond)
                walk(node.step)
                walk(node.body)
            elif isinstance(node, ReturnStmt):
                walk(node.expr)
            elif isinstance(node, ExprStmt):
                walk(node.expr)
            elif isinstance(node, CallExpr):
                sig = self.func_sigs.get(node.name)
                if sig is not None:
                    for arg, param in zip(node.args, sig.params):
                        if (
                            param.ref_mode in ("out", "inout")
                            and param.type_name in PRIMITIVE_TYPES
                            and isinstance(arg, Ident)
                        ):
                            boxed.add(arg.name)
                for a in node.args:
                    walk(a)
            elif isinstance(node, MethodCallExpr):
                walk(node.obj)
                for a in node.args:
                    walk(a)
            elif isinstance(node, (BinaryOp, AssignOp)):
                walk(node.left if isinstance(node, BinaryOp) else node.target)
                walk(node.right if isinstance(node, BinaryOp) else node.value)
            elif isinstance(node, UnaryOp):
                walk(node.expr)
            elif isinstance(node, TernaryOp):
                walk(node.cond)
                walk(node.then_expr)
                walk(node.else_expr)
            elif isinstance(node, IndexExpr):
                walk(node.obj)
                walk(node.index)
            elif isinstance(node, PostOp):
                walk(node.target)
            elif isinstance(node, ArrayLit):
                for it in node.items:
                    walk(it)

        walk(func.body)
        return boxed

    def _collect_local_names(self, func: FuncDef) -> set[str]:
        names: set[str] = {p.name for p in func.params}

        def walk(node: Any) -> None:
            if node is None:
                return
            if isinstance(node, Block):
                for s in node.stmts:
                    walk(s)
            elif isinstance(node, VarDecl):
                for vname, _ in node.decls:
                    names.add(vname)
            elif isinstance(node, IfStmt):
                walk(node.then_branch)
                walk(node.else_branch)
            elif isinstance(node, WhileStmt):
                walk(node.body)
            elif isinstance(node, ForStmt):
                walk(node.init)
                walk(node.body)

        walk(func.body)
        return names

    def emit_module(self) -> str:
        lines: list[str] = []
        lines.append("def _init_globals():")
        for g in self.globals_list:
            lines.append(f"    global {g.name}")
        for g in self.globals_list:
            if g.init_expr is None:
                rhs = self._default_expr_py(g.type_name)
            elif g.type_name == "array<string>" and isinstance(g.init_expr, ArrayLit):
                items = ", ".join(self._emit_expr(it, [], set()) for it in g.init_expr.items)
                rhs = f"ASArray([{items}])"
            elif g.type_name == "array<int>" and isinstance(g.init_expr, ArrayLit):
                items = ", ".join(self._emit_expr(it, [], set()) for it in g.init_expr.items)
                rhs = f"ASIntArray([{items}])"
            elif g.type_name == "string":
                rhs = f"ASString.from_val({self._emit_expr(g.init_expr, [], set())})"
            else:
                rhs = self._emit_expr(g.init_expr, [], set())
            lines.append(f"    {g.name} = {rhs}")
        lines.append("")
        lines.append("_init_globals()")
        lines.append("")

        for func in self.funcs_list:
            lines.extend(self._emit_func(func))
            lines.append("")

        return "\n".join(lines)

    def _lookup(self, name: str, scopes: list[dict[str, tuple[str, str]]]) -> tuple[str, str, bool]:
        """Returns (py_name, type_name, is_local)."""
        for scope in reversed(scopes):
            if name in scope:
                py_name, tname = scope[name]
                return py_name, tname, True
        if name in self.global_types:
            return name, self.global_types[name], False
        return name, "", False

    def _emit_func(self, func: FuncDef) -> list[str]:
        boxed = self._collect_boxed_locals(func)
        local_names = self._collect_local_names(func)
        used_globals = [g.name for g in self.globals_list if g.name not in local_names]

        param_parts: list[str] = []
        root_scope: dict[str, tuple[str, str]] = {}
        for p in func.params:
            root_scope[p.name] = (p.name, p.type_name)
            if p.default_expr is not None:
                default_py = self._emit_expr(p.default_expr, [], set())
                param_parts.append(f"{p.name}={default_py}")
            else:
                param_parts.append(p.name)

        lines: list[str] = [f"def {func.name}({', '.join(param_parts)}):"]
        if used_globals:
            lines.append(f"    global {', '.join(used_globals)}")

        # Parameter value-copy / normalization semantics
        for p in func.params:
            if p.type_name == "string":
                if p.ref_mode in ("out", "inout") or (
                    func.name == "Translate"
                    and p.ref_mode == "in"
                    and p.name in ("SrcLang", "DstLang")
                ):
                    lines.append(
                        f"    if not isinstance({p.name}, ASString): {p.name} = ASString.from_val({p.name})"
                    )
                else:
                    lines.append(f"    {p.name} = ASString.from_val({p.name})")
            elif p.type_name in ("array<string>", "array<int>") and p.ref_mode == "":
                lines.append(f"    {p.name} = {p.name}.copy()")
            elif p.type_name in PRIMITIVE_TYPES and p.ref_mode in ("out", "inout"):
                lines.append(f"    if not isinstance({p.name}, Box): {p.name} = Box({p.name})")

        scopes = [root_scope]
        body_lines = self._emit_block_stmts(func.body, scopes, boxed, func.ret_type, indent=1)
        if not body_lines:
            body_lines = ["    pass"]
        lines.extend(body_lines)
        return lines

    def _emit_block_stmts(
        self,
        block: Block,
        scopes: list[dict[str, tuple[str, str]]],
        boxed: set[str],
        ret_type: str,
        indent: int,
    ) -> list[str]:
        scopes.append({})
        out: list[str] = []
        for stmt in block.stmts:
            out.extend(self._emit_stmt(stmt, scopes, boxed, ret_type, indent))
        scopes.pop()
        return out

    def _declare_local(
        self,
        vname: str,
        tname: str,
        scopes: list[dict[str, tuple[str, str]]],
    ) -> str:
        # Mangle if name already exists in an enclosing local scope
        exists_outer = any(vname in sc for sc in scopes)
        py_name = self._fresh(vname) if exists_outer else vname
        scopes[-1][vname] = (py_name, tname)
        return py_name

    def _emit_stmt(
        self,
        stmt: Any,
        scopes: list[dict[str, tuple[str, str]]],
        boxed: set[str],
        ret_type: str,
        indent: int,
    ) -> list[str]:
        pad = "    " * indent

        if isinstance(stmt, Block):
            return self._emit_block_stmts(stmt, scopes, boxed, ret_type, indent)

        if isinstance(stmt, VarDecl):
            out: list[str] = []
            for vname, init in stmt.decls:
                # Evaluate initializer BEFORE registering name in current scope
                if init is None:
                    rhs = self._default_expr_py(stmt.type_name)
                elif stmt.type_name == "string":
                    rhs = f"ASString.from_val({self._emit_expr(init, scopes, boxed)})"
                elif stmt.type_name == "array<string>":
                    if isinstance(init, ArrayLit):
                        items = ", ".join(self._emit_expr(it, scopes, boxed) for it in init.items)
                        rhs = f"ASArray([{items}])"
                    else:
                        rhs = f"({self._emit_expr(init, scopes, boxed)}).copy()"
                elif stmt.type_name == "array<int>":
                    if isinstance(init, ArrayLit):
                        items = ", ".join(self._emit_expr(it, scopes, boxed) for it in init.items)
                        rhs = f"ASIntArray([{items}])"
                    else:
                        rhs = f"({self._emit_expr(init, scopes, boxed)}).copy()"
                else:
                    rhs = self._emit_expr(init, scopes, boxed)

                py_name = self._declare_local(vname, stmt.type_name, scopes)
                if vname in boxed and stmt.type_name in PRIMITIVE_TYPES:
                    out.append(f"{pad}{py_name} = Box({rhs})")
                else:
                    out.append(f"{pad}{py_name} = {rhs}")
            return out

        if isinstance(stmt, IfStmt):
            cond_py = self._emit_expr(stmt.cond, scopes, boxed)
            out = [f"{pad}if {cond_py}:"]
            then_lines = self._emit_stmt(stmt.then_branch, scopes, boxed, ret_type, indent + 1)
            out.extend(then_lines or [f"{pad}    pass"])
            if stmt.else_branch is not None:
                out.append(f"{pad}else:")
                else_lines = self._emit_stmt(stmt.else_branch, scopes, boxed, ret_type, indent + 1)
                out.extend(else_lines or [f"{pad}    pass"])
            return out

        if isinstance(stmt, WhileStmt):
            cond_py = self._emit_expr(stmt.cond, scopes, boxed)
            out = [f"{pad}while {cond_py}:"]
            body_lines = self._emit_stmt(stmt.body, scopes, boxed, ret_type, indent + 1)
            out.extend(body_lines or [f"{pad}    pass"])
            return out

        if isinstance(stmt, ForStmt):
            scopes.append({})
            out: list[str] = []
            if stmt.init is not None:
                out.extend(self._emit_stmt(stmt.init, scopes, boxed, ret_type, indent))
            first_flag = self._fresh("for_first")
            out.append(f"{pad}{first_flag} = True")
            out.append(f"{pad}while True:")
            out.append(f"{pad}    if {first_flag}:")
            out.append(f"{pad}        {first_flag} = False")
            out.append(f"{pad}    else:")
            if stmt.step is not None:
                out.extend(self._emit_expr_stmt(stmt.step, scopes, boxed, indent + 2))
            else:
                out.append(f"{pad}        pass")
            if stmt.cond is not None:
                cond_py = self._emit_expr(stmt.cond, scopes, boxed)
                out.append(f"{pad}    if not ({cond_py}):")
                out.append(f"{pad}        break")
            body_lines = self._emit_stmt(stmt.body, scopes, boxed, ret_type, indent + 1)
            out.extend(body_lines or [f"{pad}    pass"])
            scopes.pop()
            return out

        if isinstance(stmt, ReturnStmt):
            if stmt.expr is None:
                return [f"{pad}return"]
            expr_py = self._emit_expr(stmt.expr, scopes, boxed)
            if ret_type == "string":
                return [f"{pad}return ASString.from_val({expr_py})"]
            if ret_type in ("array<string>", "array<int>"):
                return [f"{pad}return ({expr_py}).copy()"]
            return [f"{pad}return {expr_py}"]

        if isinstance(stmt, BreakStmt):
            return [f"{pad}break"]

        if isinstance(stmt, ContinueStmt):
            return [f"{pad}continue"]

        if isinstance(stmt, ExprStmt):
            return self._emit_expr_stmt(stmt.expr, scopes, boxed, indent)

        raise ValueError(f"Unsupported statement {stmt}")

    def _emit_expr_stmt(
        self,
        expr: Any,
        scopes: list[dict[str, tuple[str, str]]],
        boxed: set[str],
        indent: int,
    ) -> list[str]:
        pad = "    " * indent
        if isinstance(expr, PostOp):
            assert isinstance(expr.target, Ident)
            py_name, tname, is_local = self._lookup(expr.target.name, scopes)
            lhs = f"{py_name}.v" if (is_local and expr.target.name in boxed and tname in PRIMITIVE_TYPES) else py_name
            delta = "+= 1" if expr.op == "++" else "-= 1"
            return [f"{pad}{lhs} {delta}"]

        if isinstance(expr, AssignOp):
            rhs = self._emit_expr(expr.value, scopes, boxed)
            if isinstance(expr.target, Ident):
                py_name, tname, is_local = self._lookup(expr.target.name, scopes)
                if tname == "string":
                    if expr.op == "=":
                        return [f"{pad}{py_name}.set({rhs})"]
                    if expr.op == "+=":
                        return [f"{pad}{py_name} += {rhs}"]
                if tname in ("array<string>", "array<int>") and expr.op == "=":
                    return [f"{pad}{py_name} = ({rhs}).copy()"]
                lhs = f"{py_name}.v" if (is_local and expr.target.name in boxed and tname in PRIMITIVE_TYPES) else py_name
                return [f"{pad}{lhs} {expr.op} {rhs}"]
            if isinstance(expr.target, IndexExpr):
                obj_py = self._emit_expr(expr.target.obj, scopes, boxed)
                idx_py = self._emit_expr(expr.target.index, scopes, boxed)
                return [f"{pad}{obj_py}[{idx_py}] {expr.op} {rhs}"]
            raise ValueError(f"Unsupported assignment target {expr.target}")

        return [f"{pad}{self._emit_expr(expr, scopes, boxed)}"]

    def _emit_expr(
        self,
        expr: Any,
        scopes: list[dict[str, tuple[str, str]]],
        boxed: set[str],
    ) -> str:
        if isinstance(expr, LitInt):
            return repr(expr.value)
        if isinstance(expr, LitFloat):
            return repr(expr.value)
        if isinstance(expr, LitBool):
            return "True" if expr.value else "False"
        if isinstance(expr, LitStr):
            return f"ASString({expr.value!r})"
        if isinstance(expr, Ident):
            py_name, tname, is_local = self._lookup(expr.name, scopes)
            if is_local and expr.name in boxed and tname in PRIMITIVE_TYPES:
                return f"{py_name}.v"
            return py_name
        if isinstance(expr, UnaryOp):
            inner = self._emit_expr(expr.expr, scopes, boxed)
            if expr.op == "!":
                return f"(not ({inner}))"
            return f"({expr.op}({inner}))"
        if isinstance(expr, BinaryOp):
            l_py = self._emit_expr(expr.left, scopes, boxed)
            r_py = self._emit_expr(expr.right, scopes, boxed)
            if expr.op == "/":
                return f"_as_div({l_py}, {r_py})"
            if expr.op == "%":
                return f"_as_mod({l_py}, {r_py})"
            op = "and" if expr.op == "&&" else "or" if expr.op == "||" else expr.op
            return f"({l_py} {op} {r_py})"
        if isinstance(expr, TernaryOp):
            c_py = self._emit_expr(expr.cond, scopes, boxed)
            t_py = self._emit_expr(expr.then_expr, scopes, boxed)
            e_py = self._emit_expr(expr.else_expr, scopes, boxed)
            return f"({t_py} if ({c_py}) else {e_py})"
        if isinstance(expr, IndexExpr):
            obj_py = self._emit_expr(expr.obj, scopes, boxed)
            idx_py = self._emit_expr(expr.index, scopes, boxed)
            return f"{obj_py}[{idx_py}]"
        if isinstance(expr, MethodCallExpr):
            obj_py = self._emit_expr(expr.obj, scopes, boxed)
            args_py = ", ".join(self._emit_expr(a, scopes, boxed) for a in expr.args)
            return f"{obj_py}.{expr.method}({args_py})"
        if isinstance(expr, CallExpr):
            sig = self.func_sigs.get(expr.name)
            arg_parts: list[str] = []
            for idx, a in enumerate(expr.args):
                if (
                    sig is not None
                    and idx < len(sig.params)
                    and sig.params[idx].ref_mode in ("out", "inout")
                    and sig.params[idx].type_name in PRIMITIVE_TYPES
                    and isinstance(a, Ident)
                ):
                    py_name, _, _ = self._lookup(a.name, scopes)
                    arg_parts.append(py_name)  # pass Box directly
                else:
                    arg_parts.append(self._emit_expr(a, scopes, boxed))
            return f"{expr.name}({', '.join(arg_parts)})"
        raise ValueError(f"Unsupported expression {expr}")


class ASModule:
    """Loaded, executable AngelScript module with resettable globals and Host mock."""

    def __init__(self, globals_list: list[GlobalVar], funcs_list: list[FuncDef]):
        self.host = HostMock()
        self.ns: dict[str, Any] = {
            "ASString": ASString,
            "ASArray": ASArray,
            "ASIntArray": ASIntArray,
            "JsonValue": JsonValue,
            "JsonReader": JsonReader,
            "Box": Box,
            "_as_div": _as_div,
            "_as_mod": _as_mod,
            "formatInt": _format_int,
            "formatUInt": _as_format_uint,
            "HostIncTimeOut": self.host.HostIncTimeOut,
            "HostOpenConsole": self.host.HostOpenConsole,
            "HostUrlEncode": self.host.HostUrlEncode,
            "HostOpenHTTP": self.host.HostOpenHTTP,
            "HostGetContentHTTP": self.host.HostGetContentHTTP,
            "HostGetStatusHTTP": self.host.HostGetStatusHTTP,
            "HostCloseHTTP": self.host.HostCloseHTTP,
        }
        py_src = Transpiler(globals_list, funcs_list).emit_module()
        exec(compile(py_src, str(AS_PATH), "exec"), self.ns)

    def reset(self) -> None:
        self.ns["_init_globals"]()
        self.host.reset()

    def get(self, name: str) -> Any:
        return self.ns[name]

    def set_str(self, name: str, value: str | bytes) -> None:
        self.ns[name].set(value)

    def set_val(self, name: str, value: Any) -> None:
        self.ns[name] = value

    def call(self, name: str, *args: Any) -> Any:
        return self.ns[name](*args)


# =============================================================================
# 5. Test Runner Harness
# =============================================================================

class TestRunner:
    def __init__(self):
        self.passed = 0
        self.failed = 0
        self.failures: list[tuple[str, str]] = []

    def check(self, name: str, fn: Callable[[], None]) -> None:
        try:
            fn()
            self.passed += 1
            print(f"  [PASS] {name}")
        except Exception as exc:
            self.failed += 1
            msg = f"{type(exc).__name__}: {exc}"
            self.failures.append((name, msg))
            print(f"  [FAIL] {name} -> {msg}")


# =============================================================================
# 6. Static Invariants Suite
# =============================================================================

def _walk_ast(node: Any, visitor: Callable[[Any], None]) -> None:
    if node is None:
        return
    visitor(node)
    if isinstance(node, Block):
        for s in node.stmts:
            _walk_ast(s, visitor)
    elif isinstance(node, VarDecl):
        for _, init in node.decls:
            _walk_ast(init, visitor)
    elif isinstance(node, IfStmt):
        _walk_ast(node.cond, visitor)
        _walk_ast(node.then_branch, visitor)
        _walk_ast(node.else_branch, visitor)
    elif isinstance(node, WhileStmt):
        _walk_ast(node.cond, visitor)
        _walk_ast(node.body, visitor)
    elif isinstance(node, ForStmt):
        _walk_ast(node.init, visitor)
        _walk_ast(node.cond, visitor)
        _walk_ast(node.step, visitor)
        _walk_ast(node.body, visitor)
    elif isinstance(node, ReturnStmt):
        _walk_ast(node.expr, visitor)
    elif isinstance(node, ExprStmt):
        _walk_ast(node.expr, visitor)
    elif isinstance(node, UnaryOp):
        _walk_ast(node.expr, visitor)
    elif isinstance(node, BinaryOp):
        _walk_ast(node.left, visitor)
        _walk_ast(node.right, visitor)
    elif isinstance(node, TernaryOp):
        _walk_ast(node.cond, visitor)
        _walk_ast(node.then_expr, visitor)
        _walk_ast(node.else_expr, visitor)
    elif isinstance(node, AssignOp):
        _walk_ast(node.target, visitor)
        _walk_ast(node.value, visitor)
    elif isinstance(node, PostOp):
        _walk_ast(node.target, visitor)
    elif isinstance(node, CallExpr):
        for a in node.args:
            _walk_ast(a, visitor)
    elif isinstance(node, MethodCallExpr):
        _walk_ast(node.obj, visitor)
        for a in node.args:
            _walk_ast(a, visitor)
    elif isinstance(node, IndexExpr):
        _walk_ast(node.obj, visitor)
        _walk_ast(node.index, visitor)
    elif isinstance(node, ArrayLit):
        for it in node.items:
            _walk_ast(it, visitor)


def _count_param_arity(params_str: str) -> tuple[int, int]:
    s = params_str.strip()
    if not s:
        return (0, 0)
    parts: list[str] = []
    depth = 0
    cur: list[str] = []
    in_str = False
    for ch in s:
        if ch == '"':
            in_str = not in_str
            cur.append(ch)
        elif not in_str and ch in "<([":
            depth += 1
            cur.append(ch)
        elif not in_str and ch in ">)]":
            depth -= 1
            cur.append(ch)
        elif not in_str and ch == "," and depth == 0:
            parts.append("".join(cur).strip())
            cur = []
        else:
            cur.append(ch)
    if cur:
        parts.append("".join(cur).strip())
    max_a = len(parts)
    min_a = sum(1 for p in parts if "=" not in p)
    return (min_a, max_a)


# Embedded PotPlayer api.txt allowlist & exact (min, max) arity tables so 100%
# of API/arity checks run on CI without PotPlayer installed. Cross-checked
# against live PotPlayer api.txt whenever available locally.
EMBEDDED_POTPLAYER_HOST_GLOBALS: dict[str, list[tuple[int, int]]] = {
    "HostGetAPIVersion": [(0, 0)],
    "HostOpenConsole": [(0, 0)],
    "HostPrintUTF8": [(1, 1)],
    "HostPrintUTF16": [(1, 1)],
    "HostGetVersion": [(0, 0)],
    "HostCheckVersion": [(3, 3)],
    "HostIsWin64": [(0, 0)],
    "HostSleep": [(1, 1)],
    "HostGetTickCount": [(0, 0)],
    "HostIncTimeOut": [(1, 1)],
    "HostCheckMediaFile": [(4, 4)],
    "HostFileExist": [(1, 1)],
    "HostFolderExist": [(1, 1)],
    "HostFolderCreate": [(1, 1)],
    "HostFolderDelete": [(1, 1)],
    "HostGetScriptFolder": [(0, 0)],
    "HostGetExtensionFolder": [(0, 0)],
    "HostGetTempFolder": [(0, 0)],
    "HostGetConfigFolder": [(0, 0)],
    "HostGetExecuteFolder": [(0, 0)],
    "HostGetExtension": [(1, 1)],
    "HostMBCSToUTF8": [(1, 2)],
    "HostMBCSToUTF16": [(1, 2)],
    "HostUTF8ToMBCS": [(1, 2)],
    "HostUTF16ToMBCS": [(1, 2)],
    "HostUTF8ToUTF16": [(1, 1)],
    "HostUTF16ToUTF8": [(1, 1)],
    "HostUrlGetString": [(1, 5)],
    "HostUrlGetStringWithAPI": [(1, 5)],
    "HostOpenHTTP": [(1, 5)],
    "HostOpenHTTPWithAPI": [(1, 5)],
    "HostGetContentHTTP": [(1, 1)],
    "HostGetHeaderHTTP": [(1, 1)],
    "HostGetStatusHTTP": [(1, 1)],
    "HostCloseHTTP": [(1, 1)],
    "HostFileOpen": [(1, 1)],
    "HostFileCreate": [(1, 1)],
    "HostFileDelete": [(1, 1)],
    "HostFileClose": [(1, 1)],
    "HostFileSeek": [(2, 3)],
    "HostFileLength": [(1, 1)],
    "HostFileSetLength": [(2, 2)],
    "HostFileReadBYTE": [(1, 1)],
    "HostFileReadWORD": [(1, 1)],
    "HostFileReadDWORD": [(1, 1)],
    "HostFileReadQWORD": [(1, 1)],
    "HostFileRead": [(2, 2)],
    "HostFileWriteBYTE": [(2, 2)],
    "HostFileWriteWORD": [(2, 2)],
    "HostFileWriteDWORD": [(2, 2)],
    "HostFileWriteQWORD": [(2, 2)],
    "HostFileWrite": [(2, 2)],
    "HostUrlEncode": [(1, 1)],
    "HostUrlDecode": [(1, 1)],
    "HostBase64Enc": [(1, 1)],
    "HostBase64Dec": [(1, 1)],
    "HostDecompress": [(1, 1)],
    "HostGzipCompress": [(1, 1)],
    "HostGzipDeflate": [(1, 1)],
    "HostHashMD5": [(1, 1)],
    "HostHashSHA": [(1, 1)],
    "HostHashSHA1": [(1, 1)],
    "HostHashSHA256": [(1, 1)],
    "HostHashSHA384": [(1, 1)],
    "HostHashSHA512": [(1, 1)],
    "HostCompareMovieName": [(2, 2)],
    "HostSaveString": [(2, 2)],
    "HostLoadString": [(1, 2)],
    "HostSaveInteger": [(2, 2)],
    "HostLoadInteger": [(1, 2)],
    "HostIso639LangName": [(0, 0)],
    "HostIso3166CtryName": [(0, 0)],
    "HostRegExpParse": [(2, 2), (3, 3)],
    "HostRegExpRemove": [(2, 2)],
    "HostFixFileName": [(1, 1)],
    "HostLoadLibrary": [(1, 1)],
    "HostGetProcAddress": [(2, 2)],
    "HostFreeLibrary": [(1, 1)],
    "HostCallProcAsync": [(2, 8)],
    "HostCallProcInt": [(2, 8)],
    "HostCallProcUIntPtr": [(2, 8)],
    "HostCallProcUInt64": [(2, 8)],
    "HostInt2UIntPtr": [(1, 1)],
    "HostUInt2UIntPtr": [(1, 1)],
    "HostString2UIntPtr": [(1, 1)],
    "HostUIntPtr2String": [(1, 1)],
    "HostExecuteProgram": [(2, 2)],
    "HostFormatBitrate": [(1, 1)],
    "HostSetUrlUserAgentHTTP": [(2, 2)],
    "HostSetUrlHeaderHTTP": [(2, 2)],
    "HostSetUrlRefererHTTP": [(2, 2)],
    "HostSetUrlCookieHTTP": [(2, 2)],
    "HostGetCookie": [(0, 0)],
    "HostMessageBox": [(1, 5)],
    "HostGetPlayingFileName": [(0, 0)],
    "HostGetPlayingTitle": [(0, 0)],
    "HostCreateThread": [(1, 2)],
    "HostWaitThread": [(1, 2)],
    "HostGetScriptFileName": [(0, 0)],
}

EMBEDDED_POTPLAYER_CLASS_METHODS: dict[str, dict[str, list[tuple[int, int]]]] = {
    "string": {
        "replace": [(2, 2)],
        "Right": [(1, 1)],
        "Left": [(1, 1)],
        "TrimRight": [(0, 1)],
        "TrimLeft": [(0, 1)],
        "Trim": [(0, 1)],
        "MakeLower": [(0, 0)],
        "MakeUpper": [(0, 0)],
    },
    "JsonValue": {
        "isNull": [(0, 0)],
        "isBool": [(0, 0)],
        "isInt": [(0, 0)],
        "isUInt": [(0, 0)],
        "isInt64": [(0, 0)],
        "isUInt64": [(0, 0)],
        "isFloat": [(0, 0)],
        "isDouble": [(0, 0)],
        "isNumeric": [(0, 0)],
        "isIntegral": [(0, 0)],
        "isString": [(0, 0)],
        "isArray": [(0, 0)],
        "isObject": [(0, 0)],
        "canString": [(0, 0)],
        "asInt": [(0, 0)],
        "asUInt": [(0, 0)],
        "asInt64": [(0, 0)],
        "asUInt64": [(0, 0)],
        "asFloat": [(0, 0)],
        "asDouble": [(0, 0)],
        "asBool": [(0, 0)],
        "asString": [(0, 0)],
        "size": [(0, 0)],
        "getKeys": [(0, 0)],
    },
    "JsonReader": {
        "parse": [(2, 2)],
    },
}


def parse_potplayer_api_txt(
    path: Path,
) -> tuple[dict[str, list[tuple[int, int]]], dict[str, dict[str, list[tuple[int, int]]]]]:
    """Parse PotPlayer api.txt into global Host* functions and built-in class methods."""
    text = path.read_text(encoding="utf-8", errors="replace")
    global_funcs: dict[str, list[tuple[int, int]]] = {}
    class_methods: dict[str, dict[str, list[tuple[int, int]]]] = {}

    section = "none"
    current_class: str | None = None

    func_sig_re = re.compile(
        r"^(?!\s)(?:[\w<>@:\s]+\s+)?(Host[A-Za-z0-9_]+)\s*\(([^)]*)\)\s*$"
    )
    method_sig_re = re.compile(
        r"^\t(?:[\w<>@:\s]+\s+)?@?([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)\s*(?:const)?\s*$"
    )

    for raw_line in text.splitlines():
        line = raw_line.rstrip("\r\n")
        if "PotPlayer's builtin API" in line:
            section = "globals"
            current_class = None
            continue
        if "PotPlayer's builtin class" in line:
            section = "classes"
            current_class = None
            continue
        if "MediaPlayParse MetaData" in line or "Web page messages" in line:
            section = "other"
            current_class = None
            continue

        if section == "globals":
            m = func_sig_re.match(line)
            if m:
                fname, params = m.group(1), m.group(2)
                global_funcs.setdefault(fname, []).append(_count_param_arity(params))
        elif section == "classes":
            if line.startswith("------") and not line.startswith("--------"):
                cname = line.lstrip("-").strip()
                if cname:
                    current_class = cname
                    class_methods.setdefault(current_class, {})
                continue
            if line.startswith("------------------------"):
                cname = line.lstrip("-").strip()
                if cname in (
                    "string",
                    "IniFile",
                    "FileVersion",
                    "HttpClient",
                    "FileIO",
                    "Mutex",
                    "LockGuard",
                    "UniqueLock",
                    "CondVar",
                    "Event",
                ):
                    current_class = cname
                    class_methods.setdefault(current_class, {})
                else:
                    current_class = None
                continue
            if current_class is not None:
                m = method_sig_re.match(line)
                if m:
                    mname, params = m.group(1), m.group(2)
                    class_methods[current_class].setdefault(mname, []).append(_count_param_arity(params))

    return global_funcs, class_methods


def _extract_readme_config(path: Path) -> dict[str, tuple[str, str]]:
    text = path.read_text(encoding="utf-8")
    m = re.search(r"```angelscript\s*\r?\n(.*?)```", text, re.DOTALL)
    assert m is not None, f"Could not find ```angelscript config block in {path.name}"
    cfg: dict[str, tuple[str, str]] = {}
    for line in m.group(1).splitlines():
        line = line.strip()
        if not line or line.startswith("//"):
            continue
        dm = re.fullmatch(r"(string|bool|int|double)\s+([A-Za-z_]\w*)\s*=\s*(.+);", line)
        assert dm is not None, f"Unexpected config line in {path.name}: {line!r}"
        cfg[dm.group(2)] = (dm.group(1), dm.group(3).strip())
    return cfg


def run_static_checks(
    runner: TestRunner,
    raw_bytes: bytes,
    source_text: str,
    tokens: list[Token],
    globals_list: list[GlobalVar],
    funcs_list: list[FuncDef],
) -> None:
    print("=== Static Invariants on SubtitleTranslate - LM Studio.as ===")

    global_map = {g.name: g for g in globals_list}
    func_map = {f.name: f for f in funcs_list}

    def check_bom_and_utf8() -> None:
        assert raw_bytes.startswith(b"\xef\xbb\xbf"), "File must start with UTF-8 BOM (EF BB BF)"
        decoded = raw_bytes[3:].decode("utf-8")
        assert len(decoded) > 0

    def check_pure_crlf() -> None:
        stripped = raw_bytes.replace(b"\r\n", b"")
        bare_lf = stripped.count(b"\n")
        bare_cr = stripped.count(b"\r")
        assert bare_lf == 0 and bare_cr == 0, f"Expected pure CRLF, found bare LF={bare_lf}, bare CR={bare_cr}"

    def check_forbidden_apis() -> None:
        # Check code tokens (comments & strings stripped by lexer)
        forbidden_idents = {"MakeLower", "uint8", "resize", "removeLast"}
        found_toks = [(t.value, t.line) for t in tokens if t.kind in ("IDENT", "KW") and t.value in forbidden_idents]
        assert not found_toks, f"Forbidden tokens in code: {found_toks}"
        # Also verify raw file text
        for pat in (r"\.MakeLower\s*\(", r"\buint8\b", r"\.resize\s*\(", r"\.removeLast\s*\("):
            m = re.search(pat, source_text)
            assert m is None, f"Forbidden pattern {pat!r} found in raw text at offset {m.start()}"

    def check_balanced_delimiters() -> None:
        pairs = {"{": "}", "(": ")", "[": "]"}
        closing = {v: k for k, v in pairs.items()}
        stack: list[tuple[str, int]] = []
        for t in tokens:
            if t.kind != "OP":
                continue
            if t.value in pairs:
                stack.append((t.value, t.line))
            elif t.value in closing:
                assert stack, f"Unmatched {t.value!r} at line {t.line}"
                open_ch, open_line = stack.pop()
                assert open_ch == closing[t.value], (
                    f"Mismatched {open_ch!r} (line {open_line}) closed by {t.value!r} (line {t.line})"
                )
        assert not stack, f"Unclosed delimiters: {stack}"

    def check_no_string_indexing() -> None:
        global_types = {g.name: g.type_name for g in globals_list}
        func_ret_types = {f.name: f.ret_type for f in funcs_list}
        bad: list[tuple[str, int, str]] = []

        def infer_type(expr: Any, env: dict[str, str]) -> str:
            if isinstance(expr, Ident):
                return env.get(expr.name, global_types.get(expr.name, "unknown"))
            if isinstance(expr, LitStr):
                return "string"
            if isinstance(expr, CallExpr):
                return func_ret_types.get(expr.name, "unknown")
            if isinstance(expr, MethodCallExpr):
                if expr.method == "getKeys":
                    return "array<string>"
                if expr.method in ("substr", "Right", "asString"):
                    return "string"
                return "unknown"
            if isinstance(expr, IndexExpr):
                ot = infer_type(expr.obj, env)
                if ot == "array<string>":
                    return "string"
                if ot == "array<int>":
                    return "int"
                if ot == "JsonValue":
                    return "JsonValue"
                return "unknown"
            return "unknown"

        def walk_stmt(node: Any, env: dict[str, str], fname: str) -> None:
            if node is None:
                return
            if isinstance(node, Block):
                sub = dict(env)
                for s in node.stmts:
                    walk_stmt(s, sub, fname)
            elif isinstance(node, VarDecl):
                for vname, init in node.decls:
                    walk_expr(init, env, fname)
                    env[vname] = node.type_name
            elif isinstance(node, IfStmt):
                walk_expr(node.cond, env, fname)
                walk_stmt(node.then_branch, dict(env), fname)
                walk_stmt(node.else_branch, dict(env), fname)
            elif isinstance(node, WhileStmt):
                walk_expr(node.cond, env, fname)
                walk_stmt(node.body, dict(env), fname)
            elif isinstance(node, ForStmt):
                sub = dict(env)
                walk_stmt(node.init, sub, fname)
                walk_expr(node.cond, sub, fname)
                walk_expr(node.step, sub, fname)
                walk_stmt(node.body, sub, fname)
            elif isinstance(node, ReturnStmt):
                walk_expr(node.expr, env, fname)
            elif isinstance(node, ExprStmt):
                walk_expr(node.expr, env, fname)

        def walk_expr(node: Any, env: dict[str, str], fname: str) -> None:
            if node is None:
                return
            if isinstance(node, IndexExpr):
                t = infer_type(node.obj, env)
                if t not in ("array<string>", "array<int>", "JsonValue"):
                    bad.append((fname, node.line, t))
                walk_expr(node.obj, env, fname)
                walk_expr(node.index, env, fname)
            elif isinstance(node, BinaryOp):
                walk_expr(node.left, env, fname)
                walk_expr(node.right, env, fname)
            elif isinstance(node, AssignOp):
                walk_expr(node.target, env, fname)
                walk_expr(node.value, env, fname)
            elif isinstance(node, UnaryOp):
                walk_expr(node.expr, env, fname)
            elif isinstance(node, TernaryOp):
                walk_expr(node.cond, env, fname)
                walk_expr(node.then_expr, env, fname)
                walk_expr(node.else_expr, env, fname)
            elif isinstance(node, CallExpr):
                for a in node.args:
                    walk_expr(a, env, fname)
            elif isinstance(node, MethodCallExpr):
                walk_expr(node.obj, env, fname)
                for a in node.args:
                    walk_expr(a, env, fname)
            elif isinstance(node, PostOp):
                walk_expr(node.target, env, fname)

        for f in funcs_list:
            env = {p.name: p.type_name for p in f.params}
            walk_stmt(f.body, env, f.name)

        assert not bad, f"Non-array/JsonValue indexing detected (possible string indexing): {bad}"

    def check_potplayer_callbacks() -> None:
        expected = {
            "GetTitle": ("string", []),
            "GetVersion": ("string", []),
            "GetDesc": ("string", []),
            "GetLoginTitle": ("string", []),
            "GetLoginDesc": ("string", []),
            "GetUserText": ("string", []),
            "GetPasswordText": ("string", []),
            "ServerLogin": ("string", [("string", ""), ("string", "")]),
            "ServerLogout": ("void", []),
            "OnFinalize": ("void", []),
            "GetSrcLangs": ("array<string>", []),
            "GetDstLangs": ("array<string>", []),
            "Translate": ("string", [("string", ""), ("string", "in"), ("string", "in")]),
        }
        for name, (ret_t, params) in expected.items():
            assert name in func_map, f"Missing PotPlayer callback: {name}"
            f = func_map[name]
            assert f.ret_type == ret_t, f"{name} return type is {f.ret_type!r}, expected {ret_t!r}"
            got_params = [(p.type_name, p.ref_mode) for p in f.params]
            assert got_params == params, f"{name} params are {got_params}, expected {params}"

    def check_stream_false() -> None:
        f = func_map["BuildPostBody"]
        found = False

        def visit(node: Any) -> None:
            nonlocal found
            if isinstance(node, LitStr) and b'"stream": false' in node.value:
                found = True

        _walk_ast(f.body, visit)
        assert found, '"stream": false not found in BuildPostBody'

    def check_http_handle_balance() -> None:
        f = func_map["SendTranslationRequest"]
        open_calls: list[CallExpr] = []
        close_calls: list[CallExpr] = []

        def visit(node: Any) -> None:
            if isinstance(node, CallExpr):
                if node.name == "HostOpenHTTP":
                    open_calls.append(node)
                elif node.name == "HostCloseHTTP":
                    close_calls.append(node)

        _walk_ast(f.body, visit)
        assert len(open_calls) == 1, f"Expected 1 HostOpenHTTP call, found {len(open_calls)}"
        assert len(open_calls[0].args) == 5, "HostOpenHTTP must take 5 arguments"
        assert isinstance(open_calls[0].args[4], LitBool) and open_calls[0].args[4].value is True, (
            "HostOpenHTTP 5th argument (NoCookie) must be literal true"
        )
        assert len(close_calls) == 1, f"Expected 1 HostCloseHTTP call, found {len(close_calls)}"

        # Verify top-level statement sequence: open -> if (http == 0) return -> get content/status -> close
        stmts = f.body.stmts
        open_idx = -1
        guard_idx = -1
        close_idx = -1
        for idx, st in enumerate(stmts):
            if isinstance(st, VarDecl) and any(
                v == "http" and isinstance(init, CallExpr) and init.name == "HostOpenHTTP"
                for v, init in st.decls
            ):
                open_idx = idx
            elif (
                open_idx >= 0
                and guard_idx < 0
                and isinstance(st, IfStmt)
                and isinstance(st.cond, BinaryOp)
                and st.cond.op == "=="
                and isinstance(st.cond.left, Ident)
                and st.cond.left.name == "http"
                and isinstance(st.cond.right, LitInt)
                and st.cond.right.value == 0
            ):
                guard_idx = idx
            elif (
                isinstance(st, ExprStmt)
                and isinstance(st.expr, CallExpr)
                and st.expr.name == "HostCloseHTTP"
            ):
                close_idx = idx

        assert 0 <= open_idx < guard_idx < close_idx, (
            f"Unexpected handle lifecycle order: open={open_idx}, guard={guard_idx}, close={close_idx}"
        )
        # Ensure no ReturnStmt exists between guard_idx+1 and close_idx
        early_returns: list[Any] = []
        for st in stmts[guard_idx + 1:close_idx]:
            _walk_ast(st, lambda n: early_returns.append(n) if isinstance(n, ReturnStmt) else None)
        assert not early_returns, "Found early return between HostOpenHTTP guard and HostCloseHTTP!"

    def check_on_finalize() -> None:
        f = func_map["OnFinalize"]
        calls: list[str] = []
        _walk_ast(f.body, lambda n: calls.append(n.name) if isinstance(n, CallExpr) else None)
        assert "ServerLogout" in calls, "OnFinalize() must call ServerLogout()"

    def check_protection_tokens() -> None:
        g = global_map["ProtectionTokens"]
        assert isinstance(g.init_expr, ArrayLit), "ProtectionTokens must be an array literal"
        vals = [it.value.decode("ascii") for it in g.init_expr.items if isinstance(it, LitStr)]
        assert len(vals) == 128, f"Expected 128 ProtectionTokens, got {len(vals)}"
        assert len(set(vals)) == 128, "ProtectionTokens contains duplicate entries"
        for tok in vals:
            assert re.fullmatch(r"__POT_TAG_[A-Z]+__", tok), f"Invalid protection token format: {tok!r}"

    def check_is_ascii_vchar() -> None:
        f = func_map["IsAsciiVChar"]
        lits: list[bytes] = []
        _walk_ast(f.body, lambda n: lits.append(n.value) if isinstance(n, LitStr) else None)
        assert len(lits) == 1, f"Expected 1 string literal in IsAsciiVChar, got {len(lits)}"
        vchars = lits[0]
        expected_bytes = bytes(range(0x21, 0x7F))
        assert len(vchars) == 94, f"Expected 94 bytes in IsAsciiVChar, got {len(vchars)}"
        assert set(vchars) == set(expected_bytes), "IsAsciiVChar byte set does not match 0x21..0x7E"
        assert vchars == expected_bytes, "IsAsciiVChar bytes should match exact ordered 0x21..0x7E"

    def check_high_hex_escapes() -> None:
        for t in tokens:
            if t.kind != "STR":
                continue
            hex_matches = re.findall(r"\\x([0-9A-Fa-f]{2})", t.raw)
            has_high = any(int(h, 16) >= 0x80 for h in hex_matches)
            if has_high:
                assert t.raw == r'"\xEF\xBB\xBF"' and t.value == b"\xef\xbb\xbf", (
                    f"High hex escape outside UTF-8 BOM literal at line {t.line}: {t.raw}"
                )

    def check_readme_config_sync() -> None:
        config_names = [
            "DefaultBaseUrl",
            "DefaultModel",
            "RequestTemperature",
            "RequestMaxTokens",
            "RequestTopP",
            "RequestFrequencyPenalty",
            "RequestPresencePenalty",
            "EnableRequestTimeout",
            "RequestTimeoutMs",
            "DebugMode",
            "ProtectSubtitleMarkup",
            "EnableQualityRetry",
            "MaxQualityRetries",
            "EnableSubtitleCache",
            "MaxCacheItems",
        ]
        as_cfg: dict[str, tuple[str, str]] = {}
        for name in config_names:
            assert name in global_map, f"Missing config global {name} in .as"
            g = global_map[name]
            if isinstance(g.init_expr, LitStr):
                val_str = g.init_expr.raw
            elif isinstance(g.init_expr, LitBool):
                val_str = "true" if g.init_expr.value else "false"
            elif isinstance(g.init_expr, LitInt):
                val_str = str(g.init_expr.value)
            elif isinstance(g.init_expr, LitFloat):
                val_str = str(g.init_expr.value)
            else:
                raise AssertionError(f"Unexpected initializer for {name}: {g.init_expr}")
            as_cfg[name] = (g.type_name, val_str)

        en_cfg = _extract_readme_config(README_EN_PATH)
        ko_cfg = _extract_readme_config(README_KO_PATH)
        assert en_cfg == as_cfg, f"README.md config mismatch:\n  README.md: {en_cfg}\n  .as:       {as_cfg}"
        assert ko_cfg == as_cfg, f"README.ko.md config mismatch:\n  README.ko.md: {ko_cfg}\n  .as:          {as_cfg}"

    def check_send_request_no_normalize() -> None:
        f = func_map["SendTranslationRequest"]
        calls: list[str] = []
        _walk_ast(f.body, lambda n: calls.append(n.name) if isinstance(n, CallExpr) else None)
        assert "NormalizeBaseUrl" not in calls, (
            "SendTranslationRequest must NOT call NormalizeBaseUrl (preserves /v1/v1 idempotency)"
        )

    def check_translate_guards() -> None:
        f = func_map["Translate"]
        has_dst_empty_guard = False
        has_invalid_output_check = False
        has_normalized_check = False

        def visit(node: Any) -> None:
            nonlocal has_dst_empty_guard, has_invalid_output_check, has_normalized_check
            if (
                isinstance(node, MethodCallExpr)
                and node.method == "empty"
                and isinstance(node.obj, Ident)
                and node.obj.name == "safeDstLang"
            ):
                has_dst_empty_guard = True
            if isinstance(node, CallExpr) and node.name == "IsInvalidCleanedOutput":
                has_invalid_output_check = True
            if isinstance(node, Ident) and node.name == "http_url_normalized":
                has_normalized_check = True

        _walk_ast(f.body, visit)
        assert has_dst_empty_guard, "Translate must guard safeDstLang.empty()"
        assert has_invalid_output_check, "Translate must check IsInvalidCleanedOutput"
        assert has_normalized_check, "Translate must check http_url_normalized"

        # Also verify ServerLogin & ServerLogout reset http_url_normalized
        for fn_name in ("ServerLogin", "ServerLogout"):
            assigned = False
            def v2(node: Any) -> None:
                nonlocal assigned
                if (
                    isinstance(node, AssignOp)
                    and isinstance(node.target, Ident)
                    and node.target.name == "http_url_normalized"
                ):
                    assigned = True
            _walk_ast(func_map[fn_name].body, v2)
            assert assigned, f"{fn_name} must update/reset http_url_normalized"

    def _build_api_allowlists(
        host_globals: dict[str, list[tuple[int, int]]],
        api_classes: dict[str, dict[str, list[tuple[int, int]]]],
    ) -> tuple[dict[str, list[tuple[int, int]]], dict[str, dict[str, list[tuple[int, int]]]]]:
        allowed_g: dict[str, list[tuple[int, int]]] = {
            fname: list(arities) for fname, arities in host_globals.items()
        }
        allowed_g["formatInt"] = [(1, 3)]
        allowed_g["formatUInt"] = [(1, 3)]
        allowed_g["formatFloat"] = [(1, 4)]

        for f in funcs_list:
            min_a = sum(1 for p in f.params if p.default_expr is None)
            max_a = len(f.params)
            allowed_g.setdefault(f.name, []).append((min_a, max_a))

        allowed_m: dict[str, dict[str, list[tuple[int, int]]]] = {
            "string": {
                "empty": [(0, 0)],
                "isEmpty": [(0, 0)],
                "length": [(0, 0)],
                "substr": [(0, 2)],
                "find": [(1, 2)],
                "findFirst": [(1, 2)],
                "findLast": [(1, 2)],
                "findFirstOf": [(1, 2)],
                "findLastOf": [(1, 2)],
                "findFirstNotOf": [(1, 2)],
                "findLastNotOf": [(1, 2)],
            },
            "array<string>": {
                "size": [(0, 0)],
                "length": [(0, 0)],
                "isEmpty": [(0, 0)],
                "insertLast": [(1, 1)],
                "removeAt": [(1, 1)],
                "erase": [(1, 1)],
            },
            "array<int>": {
                "size": [(0, 0)],
                "length": [(0, 0)],
                "isEmpty": [(0, 0)],
                "insertLast": [(1, 1)],
                "removeAt": [(1, 1)],
                "erase": [(1, 1)],
            },
        }
        for cname, methods in api_classes.items():
            bucket = allowed_m.setdefault(cname, {})
            for mname, arities in methods.items():
                if cname == "string" and mname in ("MakeLower", "MakeUpper"):
                    continue
                bucket.setdefault(mname, []).extend(arities)

        return allowed_g, allowed_m

    def _validate_api_calls(
        allowed_g: dict[str, list[tuple[int, int]]],
        allowed_m: dict[str, dict[str, list[tuple[int, int]]]],
    ) -> tuple[int, int, list[str]]:
        global_types: dict[str, str] = {g.name: g.type_name for g in globals_list}
        func_ret_types: dict[str, str] = {f.name: f.ret_type for f in funcs_list}
        func_ret_types.update({
            "formatInt": "string",
            "formatUInt": "string",
            "formatFloat": "string",
            "HostUrlEncode": "string",
            "HostUrlDecode": "string",
            "HostGetContentHTTP": "string",
            "HostGetHeaderHTTP": "string",
            "HostGetStatusHTTP": "int",
            "HostOpenHTTP": "uintptr",
            "HostOpenHTTPWithAPI": "uintptr",
        })

        def infer_expr_type(expr: Any, env: dict[str, str]) -> str | None:
            if isinstance(expr, LitStr):
                return "string"
            if isinstance(expr, LitInt):
                return "int"
            if isinstance(expr, LitFloat):
                return "double"
            if isinstance(expr, LitBool):
                return "bool"
            if isinstance(expr, Ident):
                return env.get(expr.name) or global_types.get(expr.name)
            if isinstance(expr, CallExpr):
                return func_ret_types.get(expr.name)
            if isinstance(expr, IndexExpr):
                base_t = infer_expr_type(expr.obj, env)
                if base_t == "JsonValue":
                    return "JsonValue"
                if base_t == "array<string>":
                    return "string"
                if base_t == "array<int>":
                    return "int"
                return None
            if isinstance(expr, MethodCallExpr):
                rt = infer_expr_type(expr.obj, env)
                if rt == "string":
                    if expr.method in ("substr", "Left", "Right", "Trim", "TrimLeft", "TrimRight"):
                        return "string"
                    if expr.method in ("find", "findFirst", "findLast", "length", "replace"):
                        return "int"
                    if expr.method in ("empty", "isEmpty"):
                        return "bool"
                elif rt == "JsonValue":
                    if expr.method == "asString":
                        return "string"
                    if expr.method in ("asInt", "asUInt", "asInt64", "asUInt64", "size"):
                        return "int"
                    if expr.method in ("asFloat", "asDouble"):
                        return "double"
                    if expr.method == "getKeys":
                        return "array<string>"
                    if expr.method.startswith("is") or expr.method in ("canString", "asBool"):
                        return "bool"
                elif rt == "JsonReader":
                    if expr.method == "parse":
                        return "bool"
                elif rt in ("array<string>", "array<int>"):
                    if expr.method in ("size", "length"):
                        return "int"
                    if expr.method == "isEmpty":
                        return "bool"
                return None
            if isinstance(expr, BinaryOp) and expr.op == "+":
                lt = infer_expr_type(expr.left, env)
                rt = infer_expr_type(expr.right, env)
                if lt == "string" or rt == "string":
                    return "string"
                if lt == "double" or rt == "double":
                    return "double"
                return lt or rt
            if isinstance(expr, TernaryOp):
                return infer_expr_type(expr.then_expr, env) or infer_expr_type(expr.else_expr, env)
            return None

        errs: list[str] = []
        calls_cnt = 0
        methods_cnt = 0

        def visit_node(node: Any, env: dict[str, str]) -> None:
            nonlocal calls_cnt, methods_cnt
            if node is None:
                return
            if isinstance(node, Block):
                sub = dict(env)
                for st in node.stmts:
                    visit_node(st, sub)
                return
            if isinstance(node, VarDecl):
                for vname, init in node.decls:
                    visit_node(init, env)
                    env[vname] = node.type_name
                return
            if isinstance(node, IfStmt):
                visit_node(node.cond, env)
                visit_node(node.then_branch, dict(env))
                visit_node(node.else_branch, dict(env))
                return
            if isinstance(node, WhileStmt):
                visit_node(node.cond, env)
                visit_node(node.body, dict(env))
                return
            if isinstance(node, ForStmt):
                sub = dict(env)
                visit_node(node.init, sub)
                visit_node(node.cond, sub)
                visit_node(node.step, sub)
                visit_node(node.body, sub)
                return
            if isinstance(node, ReturnStmt):
                visit_node(node.expr, env)
                return
            if isinstance(node, ExprStmt):
                visit_node(node.expr, env)
                return
            if isinstance(node, CallExpr):
                calls_cnt += 1
                for a in node.args:
                    visit_node(a, env)
                if node.name not in allowed_g:
                    errs.append(f"L{node.line}: unknown function '{node.name}'")
                else:
                    argc = len(node.args)
                    if not any(lo <= argc <= hi for lo, hi in allowed_g[node.name]):
                        errs.append(
                            f"L{node.line}: '{node.name}' called with {argc} args, allowed {allowed_g[node.name]}"
                        )
                return
            if isinstance(node, MethodCallExpr):
                methods_cnt += 1
                visit_node(node.obj, env)
                for a in node.args:
                    visit_node(a, env)
                rtype = infer_expr_type(node.obj, env)
                if rtype is None or rtype not in allowed_m:
                    errs.append(f"L{node.line}: cannot resolve receiver type ({rtype}) for '.{node.method}()'")
                elif node.method not in allowed_m[rtype]:
                    errs.append(f"L{node.line}: unknown method '{rtype}.{node.method}()'")
                else:
                    argc = len(node.args)
                    if not any(lo <= argc <= hi for lo, hi in allowed_m[rtype][node.method]):
                        errs.append(
                            f"L{node.line}: '{rtype}.{node.method}' called with {argc} args, allowed {allowed_m[rtype][node.method]}"
                        )
                return
            if isinstance(node, UnaryOp):
                visit_node(node.expr, env)
            elif isinstance(node, BinaryOp):
                visit_node(node.left, env)
                visit_node(node.right, env)
            elif isinstance(node, TernaryOp):
                visit_node(node.cond, env)
                visit_node(node.then_expr, env)
                visit_node(node.else_expr, env)
            elif isinstance(node, AssignOp):
                visit_node(node.target, env)
                visit_node(node.value, env)
            elif isinstance(node, PostOp):
                visit_node(node.target, env)
            elif isinstance(node, IndexExpr):
                visit_node(node.obj, env)
                visit_node(node.index, env)
            elif isinstance(node, ArrayLit):
                for it in node.items:
                    visit_node(it, env)

        for g in globals_list:
            visit_node(g.init_expr, {})
        for f in funcs_list:
            env = {p.name: p.type_name for p in f.params}
            for p in f.params:
                visit_node(p.default_expr, {})
            visit_node(f.body, env)

        return calls_cnt, methods_cnt, errs

    def check_embedded_api_allowlist() -> None:
        allowed_g, allowed_m = _build_api_allowlists(
            EMBEDDED_POTPLAYER_HOST_GLOBALS,
            EMBEDDED_POTPLAYER_CLASS_METHODS,
        )
        calls_cnt, methods_cnt, errs = _validate_api_calls(allowed_g, allowed_m)
        assert calls_cnt > 0 and methods_cnt > 0, (
            f"Expected non-zero calls checked, got calls={calls_cnt}, methods={methods_cnt}"
        )
        assert not errs, f"API allowlist/arity violations ({len(errs)}): {'; '.join(errs[:8])}"

    def check_live_api_txt_cross_check() -> None:
        live_host_globals, live_api_classes = parse_potplayer_api_txt(API_TXT)
        drift: list[str] = []
        for fname, arities in EMBEDDED_POTPLAYER_HOST_GLOBALS.items():
            if fname not in live_host_globals:
                drift.append(f"missing global {fname} in live api.txt")
            elif live_host_globals[fname] != arities:
                drift.append(f"global {fname} arity mismatch: embedded={arities}, live={live_host_globals[fname]}")
        for cname, methods in EMBEDDED_POTPLAYER_CLASS_METHODS.items():
            if cname not in live_api_classes:
                drift.append(f"missing class {cname} in live api.txt")
                continue
            for mname, arities in methods.items():
                if mname not in live_api_classes[cname]:
                    drift.append(f"missing method {cname}.{mname} in live api.txt")
                elif live_api_classes[cname][mname] != arities:
                    drift.append(
                        f"method {cname}.{mname} arity mismatch: embedded={arities}, live={live_api_classes[cname][mname]}"
                    )
        assert not drift, f"Embedded api.txt drift vs {API_TXT}: {'; '.join(drift[:8])}"

        live_g, live_m = _build_api_allowlists(live_host_globals, live_api_classes)
        _, _, live_errs = _validate_api_calls(live_g, live_m)
        assert not live_errs, f"Live api.txt call violations: {'; '.join(live_errs[:8])}"

    def check_no_bare_trim() -> None:
        # Real PotPlayer64.dll string.Trim() with default "" only strips ' ' (0x20),
        # NOT \t/\r/\n; enforce TrimWhitespace() instead.
        m = re.search(r"\.Trim(?:Left|Right)?\s*\(\s*\)", source_text)
        assert m is None, f"Bare .Trim() call found in .as source at offset {m.start()}: {m.group(0)!r}"

    def check_no_undeclared_identifiers() -> None:
        # Catch undeclared local variables/assignments, same-block redeclarations, and
        # global forward references (which Python's transpiler previously allowed silently,
        # but PotPlayer64.dll's AngelScript compiler rejects).
        known_globals = {g.name for g in globals_list}
        issues: list[str] = []

        def walk(node: Any, env: set[str], block_declared: set[str], allowed_globals: set[str], fname: str) -> None:
            if node is None:
                return
            if isinstance(node, Block):
                sub = set(env)
                sub_block: set[str] = set()
                for st in node.stmts:
                    walk(st, sub, sub_block, allowed_globals, fname)
                return
            if isinstance(node, VarDecl):
                for vname, init in node.decls:
                    walk(init, env, block_declared, allowed_globals, fname)
                    if vname in block_declared:
                        issues.append(f"{fname}: duplicate local '{vname}' in same block")
                    block_declared.add(vname)
                    env.add(vname)
                return
            if isinstance(node, IfStmt):
                walk(node.cond, env, block_declared, allowed_globals, fname)
                walk(node.then_branch, set(env), set(), allowed_globals, fname)
                walk(node.else_branch, set(env), set(), allowed_globals, fname)
                return
            if isinstance(node, WhileStmt):
                walk(node.cond, env, block_declared, allowed_globals, fname)
                walk(node.body, set(env), set(), allowed_globals, fname)
                return
            if isinstance(node, ForStmt):
                sub = set(env)
                sub_block: set[str] = set()
                walk(node.init, sub, sub_block, allowed_globals, fname)
                walk(node.cond, sub, sub_block, allowed_globals, fname)
                walk(node.step, sub, sub_block, allowed_globals, fname)
                walk(node.body, sub, sub_block, allowed_globals, fname)
                return
            if isinstance(node, ReturnStmt):
                walk(node.expr, env, block_declared, allowed_globals, fname)
                return
            if isinstance(node, ExprStmt):
                walk(node.expr, env, block_declared, allowed_globals, fname)
                return
            if isinstance(node, Ident):
                if node.name not in env and node.name not in allowed_globals:
                    issues.append(f"{fname}:L{node.line} undeclared '{node.name}'")
                return
            if isinstance(node, CallExpr):
                for a in node.args:
                    walk(a, env, block_declared, allowed_globals, fname)
                return
            if isinstance(node, MethodCallExpr):
                walk(node.obj, env, block_declared, allowed_globals, fname)
                for a in node.args:
                    walk(a, env, block_declared, allowed_globals, fname)
                return
            if isinstance(node, UnaryOp):
                walk(node.expr, env, block_declared, allowed_globals, fname)
            elif isinstance(node, BinaryOp):
                walk(node.left, env, block_declared, allowed_globals, fname)
                walk(node.right, env, block_declared, allowed_globals, fname)
            elif isinstance(node, TernaryOp):
                walk(node.cond, env, block_declared, allowed_globals, fname)
                walk(node.then_expr, env, block_declared, allowed_globals, fname)
                walk(node.else_expr, env, block_declared, allowed_globals, fname)
            elif isinstance(node, AssignOp):
                walk(node.target, env, block_declared, allowed_globals, fname)
                walk(node.value, env, block_declared, allowed_globals, fname)
            elif isinstance(node, PostOp):
                walk(node.target, env, block_declared, allowed_globals, fname)
            elif isinstance(node, IndexExpr):
                walk(node.obj, env, block_declared, allowed_globals, fname)
                walk(node.index, env, block_declared, allowed_globals, fname)
            elif isinstance(node, ArrayLit):
                for it in node.items:
                    walk(it, env, block_declared, allowed_globals, fname)

        seen_globals: set[str] = set()
        for g in globals_list:
            walk(g.init_expr, set(), set(), seen_globals, f"<global {g.name}>")
            seen_globals.add(g.name)
        for f in funcs_list:
            env = {p.name for p in f.params}
            for p in f.params:
                walk(p.default_expr, set(), set(), known_globals, f.name)
            if isinstance(f.body, Block):
                fn_env = set(env)
                fn_block = set(env)
                for st in f.body.stmts:
                    walk(st, fn_env, fn_block, known_globals, f.name)
            else:
                walk(f.body, env, set(env), known_globals, f.name)

        assert not issues, f"Compile-safety identifier issues ({len(issues)}): {'; '.join(issues[:8])}"

    runner.check("UTF-8 with BOM (EF BB BF) and valid UTF-8", check_bom_and_utf8)
    runner.check("Pure CRLF line endings (0 bare LF, 0 bare CR)", check_pure_crlf)
    runner.check("Zero forbidden APIs (.MakeLower, uint8, .resize, .removeLast)", check_forbidden_apis)
    runner.check("Zero bare .Trim() calls (PotPlayer64.dll space-only default quirk)", check_no_bare_trim)
    runner.check("Zero undeclared local identifiers/assignments (PotPlayer64.dll compile safety)", check_no_undeclared_identifiers)
    runner.check("Lexer-aware balanced {}, (), []", check_balanced_delimiters)
    runner.check("Zero string indexing (s[i] on string variables)", check_no_string_indexing)
    runner.check("All required PotPlayer API callbacks and signatures", check_potplayer_callbacks)
    runner.check("PotPlayer api.txt embedded allowlist & exact arity for all calls/methods", check_embedded_api_allowlist)
    if API_TXT.is_file():
        runner.check("Live PotPlayer api.txt cross-check matches embedded allowlist & all calls", check_live_api_txt_cross_check)
    else:
        print(f"  [INFO] Local PotPlayer api.txt not present ({API_TXT}); skipped optional live cross-check")
    runner.check('BuildPostBody includes "stream": false', check_stream_false)
    runner.check("HostOpenHTTP(..., true) and balanced HostCloseHTTP", check_http_handle_balance)
    runner.check("OnFinalize() calls ServerLogout()", check_on_finalize)
    runner.check("ProtectionTokens has 128 unique __POT_TAG_*__ tokens", check_protection_tokens)
    runner.check("IsAsciiVChar covers exact 94 bytes 0x21..0x7E", check_is_ascii_vchar)
    runner.check("High hex escapes (\\x80..\\xFF) only in UTF-8 BOM literals", check_high_hex_escapes)
    runner.check("README.md / README.ko.md / .as config defaults match", check_readme_config_sync)
    runner.check("SendTranslationRequest does NOT call NormalizeBaseUrl", check_send_request_no_normalize)
    runner.check("Translate guards safeDstLang.empty(), IsInvalidCleanedOutput, http_url_normalized", check_translate_guards)


# =============================================================================
# 7. Behavioral Verification Suite (Executes Transpiled .as Directly)
# =============================================================================

def run_behavioral_checks(runner: TestRunner, mod: ASModule) -> None:
    print("\n=== Behavioral Verification (Live Transpiled AngelScript) ===")

    def s(val: str | bytes) -> ASString:
        return ASString(val)

    def test_to_ascii_lower() -> None:
        mod.reset()
        assert mod.call("ToAsciiLower", s("ABCDEFGHIJKLMNOPQRSTUVWXYZ")).to_str() == "abcdefghijklmnopqrstuvwxyz"
        # Exhaustive 256-byte check (ASCII A..Z lowered, all other bytes 0x00..0xFF untouched)
        all_bytes = bytes(range(256))
        expected_all = bytes(b + 32 if 0x41 <= b <= 0x5A else b for b in range(256))
        assert mod.call("ToAsciiLower", s(all_bytes)).to_bytes() == expected_all
        # Turkish locale safety: ASCII 'I' must become 'i', never 'ı' (U+0131)
        prev_loc = locale.setlocale(locale.LC_CTYPE)
        try:
            try:
                locale.setlocale(locale.LC_CTYPE, "Turkish_Turkey.1254")
            except locale.Error:
                pass
            assert mod.call("ToAsciiLower", s("API_KEY_I")).to_str() == "api_key_i"
        finally:
            locale.setlocale(locale.LC_CTYPE, prev_loc)
        # UTF-8 multi-byte characters untouched
        utf8_sample = "İıÜÖÄ 한국어 日本語 🎬"
        assert mod.call("ToAsciiLower", s("Hello " + utf8_sample)).to_str() == "hello " + utf8_sample

    def test_sanitize_api_key_and_header() -> None:
        mod.reset()
        # Valid ASCII
        assert mod.call("SanitizeApiKey", s("  sk-test_123!~  ")).to_str() == "sk-test_123!~"
        all_vchars = bytes(range(0x21, 0x7F))
        assert mod.call("SanitizeApiKey", s(all_vchars)).to_bytes() == all_vchars
        assert mod.call("SanitizeHeaderValue", s("  Bearer sk-123  ")).to_str() == "Bearer sk-123"

        # Rejected characters in API key
        for bad in (
            b"sk 123",
            b"sk\r123",
            b"sk\n123",
            b"sk\x00123",
            b"sk\xc2\xa0123",      # NBSP
            b"sk\xe2\x80\x8b123",  # ZWSP
            "sk-한글".encode("utf-8"),
            b"",
            b"   ",
        ):
            assert mod.call("SanitizeApiKey", s(bad)).to_bytes() == b"", f"Expected reject for {bad!r}"

        # Rejected characters in Header value (spaces allowed inside, control/non-ASCII rejected)
        for bad in (
            b"val\r\nX-Evil: 1",
            b"val\n123",
            b"val\x00123",
            b"val\xc2\xa0123",
            b"val\xe2\x80\x8b123",
            "val-한글".encode("utf-8"),
            b"",
            b"   ",
        ):
            assert mod.call("SanitizeHeaderValue", s(bad)).to_bytes() == b"", f"Expected header reject for {bad!r}"

        # Length caps: 4096 for API key, 8192 for header value
        assert mod.call("SanitizeApiKey", s("a" * 4096)).length() == 4096
        assert mod.call("SanitizeApiKey", s("a" * 4097)).empty()
        assert mod.call("SanitizeHeaderValue", s("a" * 8192)).length() == 8192
        assert mod.call("SanitizeHeaderValue", s("a" * 8193)).empty()

    def test_normalize_base_url() -> None:
        mod.reset()
        valid_cases = [
            ("", "http://localhost:1234/"),
            ("http://localhost:1234", "http://localhost:1234/"),
            ("http://127.0.0.1:1234", "http://127.0.0.1:1234/"),
            ("http://[::1]:1234", "http://[::1]:1234/"),
            ("http://a/v1", "http://a/"),
            ("http://123.local:1234", "http://123.local:1234/"),
            ("http://lm1.local/v1", "http://lm1.local/"),
            ("http://myserver-0x1:1234", "http://myserver-0x1:1234/"),
            ("http://API.LOCAL:1234/V1/CHAT/COMPLETIONS", "http://api.local:1234/"),
            ("https://example.com:443/proxy/v1/", "https://example.com:443/proxy/"),
        ]
        prev_loc = locale.setlocale(locale.LC_CTYPE)
        try:
            try:
                locale.setlocale(locale.LC_CTYPE, "Turkish_Turkey.1254")
            except locale.Error:
                pass
            for raw, expected in valid_cases:
                got = mod.call("NormalizeBaseUrl", s(raw)).to_str()
                assert got == expected, f"NormalizeBaseUrl({raw!r}) = {got!r}, expected {expected!r}"
        finally:
            locale.setlocale(locale.LC_CTYPE, prev_loc)

        rejected_cases = [
            "http://0x7f000001:1234",
            "http://0x7f.0.0.1:1234",
            "http://0177.0x0.0.1:1234",
            "http://127.0.0.0x1:1234",
            "http://0x7f.1",
            "http://12345",
            "http://127.1",
            "http://0177.0.0.1",
            "http://localhost/api%3fredirect=evil",
            "http://localhost/api%23frag",
            "http://localhost/api%2e%2e",
            "http://localhost/api%ZZ",
            "http://localhost/api%2",
            "http://localhost/api%20",
            "http://localhost/a//b",
            "http://user:pass@localhost",
            "ftp://localhost",
            "http://localhost/" + ("a" * 2032),  # 2049 bytes > 2048
            "http://localhost/../admin",
            "http://localhost/./v1",
            "http://localhost:0",
            "http://localhost:65536",
            "http://localhost?foo=1",
            "http://localhost#frag",
            "http://localhost\\v1",
        ]
        for raw in rejected_cases:
            got = mod.call("NormalizeBaseUrl", s(raw)).to_str()
            assert got == "", f"NormalizeBaseUrl({raw!r}) should be rejected, got {got!r}"

    def test_v1_v1_idempotency_end_to_end() -> None:
        mod.reset()
        login_res = mod.call("ServerLogin", s("http://host/v1/v1"), s("")).to_str()
        assert login_res == "200 ok", f"Expected '200 ok', got {login_res!r}"
        assert mod.get("http_url").to_str() == "http://host/v1/"
        assert mod.get("http_url_normalized") is True

        mod.host.queue_response(
            200,
            json.dumps({"choices": [{"message": {"content": "안녕하세요"}, "finish_reason": "stop"}]}),
        )
        out = mod.call("Translate", s("Hello"), s("English"), s("Korean")).to_str()
        assert out == "안녕하세요", f"Unexpected Translate output: {out!r}"
        assert len(mod.host.requests) == 1
        assert mod.host.requests[0]["url"] == "http://host/v1/v1/chat/completions", (
            f"Expected /v1/v1/chat/completions, got {mod.host.requests[0]['url']!r}"
        )
        assert mod.host.requests[0]["no_cookie"] is True
        assert not mod.host.open_handles, "HTTP handle leak detected!"

        # OnFinalize clears credentials, normalized flag, and cache
        mod.call("OnFinalize")
        assert mod.get("http_url").to_str() == ""
        assert mod.get("http_url_normalized") is False
        assert mod.get("api_key").to_str() == ""
        assert mod.get("CacheKeys").size() == 0
        assert mod.get("CacheValues").size() == 0

    def test_options_and_server_login() -> None:
        mod.reset()
        assert mod.call("HasOption", s("API_KEY=sk-123"), s("api_key")) is True
        assert mod.call("GetOptionValue", s("API_KEY=sk-123"), s("api_key")).to_str() == "sk-123"
        assert mod.call("GetOptionValue", s("model=qwen;key=abc=="), s("model")).to_str() == "qwen"
        assert mod.call("GetOptionValue", s("model=qwen;key=abc=="), s("key")).to_str() == "abc=="

        # Empty model= must NOT be treated as a raw API key
        assert mod.call("ServerLogin", s("http://localhost:1234"), s("model=")).to_str() == "200 ok"
        assert mod.get("runtime_model").to_str() == ""
        assert mod.get("api_key").to_str() == ""

        # Plain text without recognized option name is treated as raw API key
        assert mod.call("ServerLogin", s("http://localhost:1234"), s("raw-secret-token")).to_str() == "200 ok"
        assert mod.get("api_key").to_str() == "raw-secret-token"

        # Invalid API key fails login cleanly
        assert mod.call("ServerLogin", s("http://localhost:1234"), s("key=bad key")).to_str() == "fail"
        assert mod.get("http_url").to_str() == ""
        assert mod.get("api_key").to_str() == ""

    def test_json_numbers_and_post_body() -> None:
        mod.reset()
        # Signed penalties: -0 and -0.0 normalize to "0"
        assert mod.call("SanitizeJsonNumber", s("-0"), s("0"), -2.0, 2.0).to_str() == "0"
        assert mod.call("SanitizeJsonNumber", s("-0.0"), s("0"), -2.0, 2.0).to_str() == "0"
        assert mod.call("SanitizeJsonNumber", s("-1.5"), s("0"), -2.0, 2.0).to_str() == "-1.5"
        # Non-negative temperature / top_p: -0 / -0.0 fall back
        assert mod.call("SanitizeJsonNumber", s("-0"), s("0.2"), 0.0, 2.0).to_str() == "0.2"
        assert mod.call("SanitizeJsonNumber", s("-0.0"), s("0.9"), 0.0, 1.0).to_str() == "0.9"
        # Out-of-range / malformed falls back
        assert mod.call("SanitizeJsonNumber", s("9.9"), s("0.2"), 0.0, 2.0).to_str() == "0.2"
        assert mod.call("SanitizeJsonNumber", s("01"), s("0.2"), 0.0, 2.0).to_str() == "0.2"

        # BuildPostBody defaults
        body_str = mod.call("BuildPostBody", s("sys"), s("hello")).to_str()
        payload = json.loads(body_str)
        assert payload["stream"] is False
        assert payload["max_tokens"] == 4096
        assert "max_completion_tokens" not in payload
        assert payload["temperature"] == 0.2
        assert payload["top_p"] == 0.9
        assert payload["frequency_penalty"] == 0
        assert payload["presence_penalty"] == 0

        # Empty sampling fields omit key; invalid non-empty falls back; -0.0 -> 0
        mod.set_str("RequestTemperature", "")
        mod.set_str("RequestMaxTokens", "not-a-num")
        mod.set_str("RequestTopP", "")
        mod.set_str("RequestFrequencyPenalty", "-0.0")
        mod.set_str("RequestPresencePenalty", "-0")
        body2 = json.loads(mod.call("BuildPostBody", s("sys"), s("hello")).to_str())
        assert "temperature" not in body2
        assert "top_p" not in body2
        assert body2["max_tokens"] == 4096
        assert body2["frequency_penalty"] == 0
        assert body2["presence_penalty"] == 0

        # M5: RequestTopP = "0" / "0.0" falls back to "0.9" (exclusiveMin=true), while "1" / "0.5" emit cleanly
        for zero_top_p in ("0", "0.0"):
            mod.set_str("RequestTopP", zero_top_p)
            body_tp0 = json.loads(mod.call("BuildPostBody", s("sys"), s("hello")).to_str())
            assert body_tp0["top_p"] == 0.9, f"RequestTopP={zero_top_p!r} should fall back to 0.9, got {body_tp0['top_p']!r}"
        mod.set_str("RequestTopP", "1")
        assert json.loads(mod.call("BuildPostBody", s("sys"), s("hello")).to_str())["top_p"] == 1
        mod.set_str("RequestTopP", "0.5")
        assert json.loads(mod.call("BuildPostBody", s("sys"), s("hello")).to_str())["top_p"] == 0.5

        # EscapeJson escapes \, ", and all control chars 0x00..0x1F
        ctrl = bytes([0x5C, 0x22] + list(range(0x00, 0x20)))
        escaped = mod.call("EscapeJson", s(ctrl)).to_str()
        decoded_ctrl = json.loads('"' + escaped + '"')
        assert decoded_ctrl.encode("latin-1") == ctrl

    def test_redact_secrets() -> None:
        mod.reset()
        # Active api_key + EscapeJson(api_key)
        mod.set_str("api_key", 'tok"en\\123')
        r_active = mod.call("RedactSecrets", s('failed with tok"en\\123 and json tok\\"en\\\\123')).to_str()
        assert 'tok"en\\123' not in r_active and 'tok\\"en\\\\123' not in r_active
        mod.set_str("api_key", "")

        secret_cases = [
            ('{"api_key":"secret123"}', "secret123"),
            ('{\\"api_key\\":\\"secret123\\"}', "secret123"),
            ('{"api_key" : "secret123"}', "secret123"),
            ("password = hunter2", "hunter2"),
            ("openai_api_key=secret_oa", "secret_oa"),
            ("user_token=secret_ut", "secret_ut"),
            ("Authorization: Bearer sk-123", "sk-123"),
            ("AUTHORIZATION: Bearer sk-123", "sk-123"),
            ("Authorization: Api-Key secret_ak", "secret_ak"),
            ('Authorization: Digest username="alice", response="deadbeef"', "deadbeef"),
            ("Authorization: AWS4-HMAC-SHA256 Credential=AKIA, Signature=sig123", "sig123"),
            ('{"error": "Authorization: Bearer tok999"}', "tok999"),
            ('Cookie: session="a_secret"; csrf="b_secret"', "b_secret"),
            ("Set-Cookie: sid=xyz789; HttpOnly", "xyz789"),
            ("http://user:pa;ss@localhost:1234/v1", "pa;ss"),
            ("http://user:a&b@localhost:1234", "a&b"),
            (r"http:\/\/user:pass123@localhost:1234\/v1", "pass123"),
            ("api_key=[REDACTED]actualsecret", "actualsecret"),
            ("api_key=[REDACTED][REDACTED]secret", "secret"),
            # Contraction apostrophes before full-header redaction (M1)
            ("Can't authenticate: Authorization: Digest realm='foo', response='secret123'", "secret123"),
            ("Can't send header: Cookie: session='abc'; auth='secret123'", "secret123"),
            ("It's invalid: Authorization: Bearer tok'en123", "en123"),
            # Doubly-escaped JSON quotes inside escaped-quote header values (M2)
            (r'{\"authorization\":\"Digest username=\\\"alice\\\", response=\\\"deadbeef\\\"\"}', "deadbeef"),
            # Hyphenated query parameters (L1)
            ("https://api.example.com/v1?x-api-key=mysecret999&foo=1", "mysecret999"),
            ("https://api.example.com/v1?x-auth-token=authtok888&foo=1", "authtok888"),
            # Round 5 H1: Bearer token= / key= / api_key=
            ('Invalid header: Bearer token="my-super-secret-123"', "my-super-secret-123"),
            (r'{"error": "Invalid Bearer token=\"secret123\""}', "secret123"),
            ('Bearer key="SECRET"', "SECRET"),
            ('Bearer api_key="SECRET"', "SECRET"),
            # Round 5 H2: URL userinfo containing single quotes & JSON-escaped slashes
            ("http://alice:p'ass123@localhost:1234/v1", "p'ass123"),
            (r"https:\/\/user:p'ass@host\/v1", "p'ass"),
            ("'http://alice:pass@localhost:1234'", "pass"),
            # Round 5 L1: Quoted key=value forms
            ('"api_key"="secret999"', "secret999"),
            ("'api_key'='secret999'", "secret999"),
            (r'\"api_key\"=\"secret999\"', "secret999"),
            # Provider tokens
            ("err sk-lm-abcdef123456", "abcdef123456"),
            ("err sk-or-v1-abcdef123", "abcdef123"),
            ("err sk-proj-abcdef123", "abcdef123"),
            ("err sk-ant-api03-abcdef", "abcdef"),
            ("err sk-svcacct-abcdef", "abcdef"),
            ("err gsk_abcdef123456", "abcdef123456"),
            ("err hf_abcdef123456", "abcdef123456"),
            ("err xai-abcdef123456", "abcdef123456"),
            ("err ghp_abcdef123456", "abcdef123456"),
            ("err gho_abcdef123456", "abcdef123456"),
            ("err github_pat_abcdef123", "abcdef123"),
            ("err sk-1234567890abcdef", "1234567890abcdef"),
        ]
        problems: list[str] = []
        for raw, secret in secret_cases:
            red1 = mod.call("RedactSecrets", s(raw)).to_str()
            if secret in red1:
                problems.append(f"LEAK {secret!r} in RedactSecrets({raw!r}) -> {red1!r}")
            elif "[REDACTED]" not in red1:
                problems.append(f"NO_MASK in RedactSecrets({raw!r}) -> {red1!r}")
            red2 = mod.call("RedactSecrets", s(red1)).to_str()
            if red2 != red1:
                problems.append(f"NOT_IDEMPOTENT on {raw!r}: 1st={red1!r}, 2nd={red2!r}")

        # Short generic sk- preserved
        short_res = mod.call("RedactSecrets", s("code sk-abc ok")).to_str()
        if short_res != "code sk-abc ok":
            problems.append(f"Short sk- altered: {short_res!r}")

        # Round 5 H2: single-quoted URL preserves outer single quotes
        sq_url_red = mod.call("RedactSecrets", s("'http://alice:pass@localhost:1234'")).to_str()
        if sq_url_red != "'http://[REDACTED]@localhost:1234'":
            problems.append(f"Single-quoted URL outer quotes corrupted: {sq_url_red!r}")

        assert not problems, "; ".join(problems)

    def test_redact_and_cap_error() -> None:
        mod.reset()
        # Mixed ASCII + UTF-8 > 512 bytes: <= 512 bytes, ends with "...", valid UTF-8
        mixed = ("A" * 508) + ("가나다라마바사" * 5)
        capped_mixed = mod.call("RedactAndCapError", s(mixed)).to_bytes()
        assert len(capped_mixed) <= 512 and capped_mixed.endswith(b"...")
        capped_mixed.decode("utf-8")

        # Pure multi-byte UTF-8 > 512 bytes: must NOT split a multi-byte UTF-8 sequence
        pure_korean = "가" * 200  # 600 bytes UTF-8
        capped_ko = mod.call("RedactAndCapError", s(pure_korean)).to_bytes()
        assert len(capped_ko) <= 512 and capped_ko.endswith(b"...")
        capped_ko.decode("utf-8")

        # 2-byte UTF-8 > 512 bytes
        two_byte = "é" * 300  # 600 bytes UTF-8
        capped_2b = mod.call("RedactAndCapError", s(two_byte)).to_bytes()
        assert len(capped_2b) <= 512 and capped_2b.endswith(b"...")
        capped_2b.decode("utf-8")

        # 4-byte emoji UTF-8 > 512 bytes
        four_byte = "😀" * 150  # 600 bytes UTF-8
        capped_4b = mod.call("RedactAndCapError", s(four_byte)).to_bytes()
        assert len(capped_4b) <= 512 and capped_4b.endswith(b"...")
        capped_4b.decode("utf-8")

        # Fallback `else` branch when HostUrlEncode returns non-%XX output for high bytes
        orig_url_encode = mod.ns["HostUrlEncode"]
        mod.ns["HostUrlEncode"] = lambda text: ASString(text.to_bytes())
        try:
            fallback_mixed = ("A" * 500) + ("가" * 50)
            capped_fb_mixed = mod.call("RedactAndCapError", s(fallback_mixed)).to_bytes()
            assert len(capped_fb_mixed) <= 512 and capped_fb_mixed.endswith(b"...")
            # Loop steps cut back while safe[cut] is non-ASCII, stopping at index 499 ('A').
            assert capped_fb_mixed.decode("utf-8") == ("A" * 499) + "..."

            fallback_pure = "가" * 200
            capped_fb_pure = mod.call("RedactAndCapError", s(fallback_pure)).to_bytes()
            assert len(capped_fb_pure) <= 512 and capped_fb_pure.endswith(b"...")
            assert capped_fb_pure.decode("utf-8") == "..."
        finally:
            mod.ns["HostUrlEncode"] = orig_url_encode

    def test_redact_secrets_performance() -> None:
        mod.reset()
        # ToAsciiLower's exact 256-byte behavior is already verified in test_to_ascii_lower;
        # substitute C-speed bytes.translate only during this 96 KB throughput check so we
        # measure RedactSecrets' algorithmic O(N) complexity rather than Python loop overhead.
        ascii_trans = bytes.maketrans(b"ABCDEFGHIJKLMNOPQRSTUVWXYZ", b"abcdefghijklmnopqrstuvwxyz")
        orig_lower = mod.ns["ToAsciiLower"]
        all_bytes = bytes(range(256))
        assert orig_lower(s(all_bytes)).to_bytes() == all_bytes.translate(ascii_trans)
        mod.ns["ToAsciiLower"] = lambda text: ASString(text._buf.translate(ascii_trans))
        try:
            big = "key=a " * 16000  # 96 KB
            t0 = time.perf_counter()
            out = mod.call("RedactSecrets", s(big)).to_str()
            elapsed = time.perf_counter() - t0
        finally:
            mod.ns["ToAsciiLower"] = orig_lower
        assert "key=[REDACTED]" in out
        assert elapsed < 1.0, f"RedactSecrets(96KB) took {elapsed:.3f}s (expected < 1.0s)"

    def test_response_parsing() -> None:
        mod.reset()
        # Non-visible content part types
        for hidden in (
            "refusal", "summary", "summary_text",
            "reasoning_text", "thinking_delta", "thought_process", "redacted_thinking",
        ):
            assert mod.call("IsNonVisibleContentPartType", s(hidden)) is True, f"{hidden} should be hidden"
        assert mod.call("IsNonVisibleContentPartType", s("text")) is False
        assert mod.call("IsNonVisibleContentPartType", s("output_text")) is False

        # ExtractContentPart
        def parse_jv(obj: Any) -> JsonValue:
            jv = JsonValue()
            ok = JsonReader().parse(s(json.dumps(obj)), jv)
            assert ok
            return jv

        assert mod.call("ExtractContentValue", parse_jv({"content": "top-obj"})).to_str() == "top-obj"
        assert mod.call("ExtractContentValue", parse_jv({"text": {"value": "nested-val"}})).to_str() == "nested-val"
        assert mod.call(
            "ExtractContentValue",
            parse_jv([
                {"type": "reasoning_text", "text": "secret thought"},
                {"type": "refusal", "text": "nope"},
                {"type": "summary_text", "text": "sum"},
                {"type": "text", "text": "", "content": [{"text": {"value": "visible!"}}]},
            ]),
        ).to_str() == "visible!"

        # findContent depth=32 & nodes=2000 bounds (600-level nesting must NOT overflow!)
        deep: Any = {"content": "too-deep"}
        for _ in range(600):
            deep = {"nested": deep}
        assert mod.call("findContent", JsonValue(deep)).to_str() == ""

        wide = {"items": [{"k": i} for i in range(2500)] + [{"content": "after-budget"}]}
        assert mod.call("findContent", JsonValue(wide)).to_str() == ""

        # Skips non-visible keys
        skipped = {
            "refusal": {"content": "no"},
            "summary": {"content": "no"},
            "thought": {"content": "no"},
            "thoughts": {"content": "no"},
            "reasoning_details": {"content": "no"},
            "data": {"content": "yes"},
        }
        assert mod.call("findContent", JsonValue(skipped)).to_str() == "yes"

        # getErrorMessage
        assert mod.call("getErrorMessage", parse_jv({"error": {"message": "bad key"}})).to_str() == "bad key"
        assert mod.call("getErrorMessage", parse_jv({"error": "plain err"})).to_str() == "plain err"
        assert mod.call("getErrorMessage", parse_jv({"choices": [{"error": {"message": "choice err"}}]})).to_str() == "choice err"
        assert mod.call("getErrorMessage", parse_jv({"detail": "fast api err"})).to_str() == "fast api err"
        assert mod.call("getErrorMessage", parse_jv({"detail": [{"msg": "field required"}]})).to_str() == "field required"
        assert mod.call("getErrorMessage", parse_jv({"error": {"metadata": {"raw": "upstream raw"}}})).to_str() == "upstream raw"
        assert mod.call("getErrorMessage", parse_jv({"error": {"code": "rate_limit"}})).to_str() == "rate_limit"
        assert mod.call("getErrorMessage", parse_jv({"error": {"code": 429}})).to_str() == "429"
        assert mod.call("getErrorMessage", parse_jv({"error": {"type": "invalid_request"}})).to_str() == "invalid_request"
        assert mod.call("getErrorMessage", parse_jv({"message": "http200 err msg"})).to_str() == "http200 err msg"

        # Round 5 M1: 64-bit int code (no overflow), bool code (not "1"), error.msg, detail obj/array, empty choices
        assert mod.call("ExtractErrorObjectMessage", parse_jv({"code": 999999999999})).to_str() == "999999999999"
        assert mod.call("ExtractErrorObjectMessage", parse_jv({"code": True})).to_str() == ""
        assert mod.call("ExtractErrorObjectMessage", parse_jv({"code": False})).to_str() == ""
        assert mod.call("ExtractErrorObjectMessage", parse_jv({"msg": "short msg error"})).to_str() == "short msg error"
        assert mod.call("getErrorMessage", parse_jv({"detail": {"message": "detail object error"}})).to_str() == "detail object error"
        assert mod.call("getErrorMessage", parse_jv({"detail": [{"message": "detail item 0"}]})).to_str() == "detail item 0"
        assert mod.call("getErrorMessage", parse_jv({"detail": [{}, "detail item 1"]})).to_str() == "detail item 1"
        assert mod.call("getErrorMessage", parse_jv({"choices": [], "detail": "empty choices detail"})).to_str() == "empty choices detail"
        assert mod.call("getErrorMessage", parse_jv({"choices": [], "message": "empty choices message"})).to_str() == "empty choices message"

        # getFinishReason priority: error / content_filter > length > first
        assert mod.call(
            "getFinishReason",
            parse_jv({"choices": [{"finish_reason": "stop"}, {"finish_reason": " LENGTH "}]}),
        ).to_str() == "length"
        assert mod.call(
            "getFinishReason",
            parse_jv({"choices": [{"finish_reason": "length"}, {"finish_reason": " Content_Filter "}]}),
        ).to_str() == "content_filter"
        assert mod.call(
            "getFinishReason",
            parse_jv({"choices": [{"finish_reason": "length"}, {"finish_reason": "ERROR"}]}),
        ).to_str() == "error"

        # TryParseSseResponse
        sse_ok = (
            b"\xef\xbb\xbf"
            b": keep-alive\r\n"
            b"event: message\r\n"
            b"id: 1\r\n"
            b'data: {"choices":[{"delta":{"content":"\xec\x95\x88\xeb\x85\x95"}}]}\r\n'
            b'data: {"choices":[{"delta":{"content":"\xed\x95\x98\xec\x84\xb8\xec\x9a\x94"},"finish_reason":"stop"}]}\r\n'
            b"data: [DONE]\r\n"
        )
        out_content = ASString()
        out_err = ASString()
        assert mod.call("TryParseSseResponse", s(sse_ok), False, 200, out_content, out_err) is True
        assert out_content.to_str() == "안녕하세요"
        assert out_err.to_str() == ""

        # SSE chunk error
        sse_err = 'data: {"error":{"message":"overloaded"}}\n'
        assert mod.call("TryParseSseResponse", s(sse_err), False, 200, out_content, out_err) is True
        assert "overloaded" in out_err.to_str() and out_content.empty()

        # SSE finish_reason: length
        sse_len = 'data: {"choices":[{"delta":{"content":"cut"},"finish_reason":"length"}]}\ndata: [DONE]\n'
        assert mod.call("TryParseSseResponse", s(sse_len), False, 200, out_content, out_err) is True
        assert "truncated" in out_err.to_str().lower()

        # Non-SSE returns False
        assert mod.call("TryParseSseResponse", s("<html>502 Bad Gateway</html>"), True, 502, out_content, out_err) is False

        # Round 5 H4: SSE delta+summary deduplication, multi-line data:, event: error, indented rejection, [DONE]-only
        sse_dedup = (
            'data: {"choices":[{"delta":{"content":"안"}}]}\n\n'
            'data: {"choices":[{"delta":{"content":"녕"}}]}\n\n'
            'data: {"choices":[{"message":{"content":"안녕"},"finish_reason":"stop"}]}\n\n'
            "data: [DONE]\n"
        )
        assert mod.call("TryParseSseResponse", s(sse_dedup), False, 200, out_content, out_err) is True
        assert out_content.to_str() == "안녕", f"Expected deduplicated '안녕', got {out_content.to_str()!r}"
        assert out_err.to_str() == ""

        sse_multiline = (
            'data: {"choices":[\n'
            'data:   {"delta":{"content":"멀티라인"}}\n'
            "data: ]}\n\n"
            "data: [DONE]\n"
        )
        assert mod.call("TryParseSseResponse", s(sse_multiline), False, 200, out_content, out_err) is True
        assert out_content.to_str() == "멀티라인"
        assert out_err.to_str() == ""

        sse_err_after_delta = (
            'data: {"choices":[{"delta":{"content":"부분"}}]}\n\n'
            "event: error\n"
            "data: upstream overloaded\n\n"
        )
        assert mod.call("TryParseSseResponse", s(sse_err_after_delta), False, 200, out_content, out_err) is True
        assert out_content.to_str() == "", f"Partial text leaked on event: error: {out_content.to_str()!r}"
        assert "upstream overloaded" in out_err.to_str()

        sse_err_json = 'event: error\ndata: {"status":"overloaded"}\n\n'
        assert mod.call("TryParseSseResponse", s(sse_err_json), False, 200, out_content, out_err) is True
        assert out_content.to_str() == ""
        assert "overloaded" in out_err.to_str()

        sse_429_err = "event: error\ndata: rate limit exceeded\n\n"
        assert mod.call("TryParseSseResponse", s(sse_429_err), True, 429, out_content, out_err) is True
        assert out_content.to_str() == ""
        assert out_err.to_str() == "HTTP 429 API error: rate limit exceeded"

        sse_indented = '  data: {"choices":[{"delta":{"content":"nope"}}]}\n'
        assert mod.call("TryParseSseResponse", s(sse_indented), False, 200, out_content, out_err) is False

        assert mod.call("TryParseSseResponse", s("data: [DONE]\n"), False, 200, out_content, out_err) is True
        assert out_content.to_str() == ""
        assert out_err.to_str() == "No translation content in response."

    def test_markup_cleanup_and_quality_gate() -> None:
        mod.reset()
        # FindHtmlTagEnd 2048-char cap performance
        evil_html = '<a "' * 2500  # 10 KB
        t0 = time.perf_counter()
        end_idx = mod.call("FindHtmlTagEnd", s(evil_html), 0)
        elapsed = time.perf_counter() - t0
        assert end_idx == -1
        assert elapsed < 0.5, f"FindHtmlTagEnd(10KB) took {elapsed:.3f}s"

        # HasInvalidProtectedTokens (Round 5 M3): EN<->KO reordering passes; missing/duplicate/inverted fail
        toks = ASArray([s("__POT_TAG_A__"), s("__POT_TAG_B__"), s("__POT_TAG_C__"), s("__POT_TAG_D__")])
        parts = ASArray([s("<i>"), s("</i>"), s("<b>"), s("</b>")])
        reordered = s("__POT_TAG_C__그 책을__POT_TAG_D__ __POT_TAG_A__앨리스에게__POT_TAG_B__")
        assert mod.call("HasInvalidProtectedTokens", reordered, toks, parts) is False
        missing = s("__POT_TAG_A__안녕__POT_TAG_B__ __POT_TAG_C__세계")
        assert mod.call("HasInvalidProtectedTokens", missing, toks, parts) is True
        dup = s("__POT_TAG_A__안녕__POT_TAG_B__ __POT_TAG_C__세계__POT_TAG_D__ __POT_TAG_A__")
        assert mod.call("HasInvalidProtectedTokens", dup, toks, parts) is True
        ab_toks = ASArray([s("__POT_TAG_A__"), s("__POT_TAG_B__")])
        ab_parts = ASArray([s("<i>"), s("</i>")])
        inverted = s("__POT_TAG_B__안녕__POT_TAG_A__")
        assert mod.call("HasInvalidProtectedTokens", inverted, ab_toks, ab_parts) is True
        # Hallucinated placeholder tokens (M3)
        for bad_tok_text in ("안녕 __POT_TAG_1__", "안녕 __POT_TAG_ZZZ__", "안녕 __pot_tag_a__", "안녕 __POT_TAG__POT_TAG_99__"):
            assert mod.call("HasUnexpectedProtectedToken", s(bad_tok_text), s("<i>Hello</i>"), ab_toks) is True, (
                f"Expected hallucinated token detection for {bad_tok_text!r}"
            )

        # StripThinkingBlocks + HasUnclosedThinkingTag + O(N) perf (Round 5 H6 / Round 6 M2)
        assert mod.call("StripThinkingBlocks", s("<THINK>hmm</THINK>안녕")).to_str() == "안녕"
        assert mod.call("StripThinkingBlocks", s("a<think>x</think>b<think>y</think>c")).to_str() == "abc"
        assert mod.call("StripThinkingBlocks", s("stray reasoning</think>실제 자막")).to_str() == "실제 자막"
        assert mod.call("StripThinkingBlocks", s("<think>never closed")).to_str() == "<think>never closed"
        assert mod.call("HasUnclosedThinkingTag", s("부분 번역 <think>still thinking")) is True
        assert mod.call("HasUnclosedThinkingTag", s("Prefix<think>secret</thought>Answer")) is True
        assert mod.call("HasUnclosedThinkingTag", s("<think>done</think>안녕")) is False

        t0 = time.perf_counter()
        many_thinks = "<think></think>" * 5000 + "끝"
        stripped_many = mod.call("StripThinkingBlocks", s(many_thinks)).to_str()
        elapsed_think = time.perf_counter() - t0
        assert stripped_many == "끝"
        assert elapsed_think < 0.5, f"StripThinkingBlocks(5000 pairs) took {elapsed_think:.3f}s"

        # StripMarkdownCodeFence (Round 5 M4)
        assert mod.call("StripMarkdownCodeFence", s("```\n안녕\n```"), s("Korean")).to_str() == "안녕"
        assert mod.call("StripMarkdownCodeFence", s("```ko\n안녕하세요\n```"), s("Korean")).to_str() == "안녕하세요"
        assert mod.call("StripMarkdownCodeFence", s("```srt\n안녕\n```"), s("Korean")).to_str() == "안녕"
        assert mod.call("StripMarkdownCodeFence", s("````\n안녕\n````"), s("Korean")).to_str() == "안녕"
        assert mod.call("StripMarkdownCodeFence", s("```__POT_TAG_A__\n안녕__POT_TAG_B__```"), s("Korean")).to_str() == "__POT_TAG_A__\n안녕__POT_TAG_B__"
        assert mod.call("StripMarkdownCodeFence", s("```Wait\nDon't go!```"), s("English")).to_str() == "Wait\nDon't go!"
        assert mod.call("StripMarkdownCodeFence", s("```Wait```"), s("English")).to_str() == "Wait"
        multi_fence = "```\nA\n```\n```\nB\n```"
        assert mod.call("StripMarkdownCodeFence", s(multi_fence), s("Korean")).to_str() == multi_fence

        # FindHereIsWrapperEnd & IsEnglishColonSafeguard & mixed-case <Br> (Round 5 M4)
        assert mod.call("FindHereIsWrapperEnd", s("Here is the translation: 안녕"), s("Korean"), s("Hello")) > 0
        assert mod.call("FindHereIsWrapperEnd", s("Here's the Korean: 안녕"), s("Korean"), s("Hello")) > 0
        assert mod.call("FindHereIsWrapperEnd", s("Here is the polished diamond: take it."), s("English"), s("x")) == -1
        assert mod.call("FindHereIsWrapperEnd", s("Here is the text: meet me at 5."), s("English"), s("x")) == -1
        assert mod.call("FindHereIsWrapperEnd", s("Here's the result: positive."), s("English"), s("x")) == -1
        assert mod.call("FindHereIsWrapperEnd", s("Here is the English teacher: Mr. Kim."), s("English"), s("x")) == -1
        assert mod.call("FindHereIsWrapperEnd", s("Here is the final version: v2"), s("English"), s("최종 버전: v2")) == -1
        assert mod.call("CleanTranslatedText", s("Here is the final version: v2"), s("English"), s("최종 버전: v2")).to_str() == "Here is the final version: v2"
        assert mod.call("CleanTranslatedText", s("Translation: Hello"), s("English"), s("번역: 안녕")).to_str() == "Translation: Hello"
        assert mod.call("HasInstructionalWrapper", s("Translation: Hello"), s("English"), s("번역: 안녕")) is False
        assert mod.call("CleanTranslatedText", s("Output: 42"), s("English"), s("출력: 42")).to_str() == "Output: 42"
        assert mod.call("HasInstructionalWrapper", s("Output: 42"), s("English"), s("출력: 42")) is False
        assert mod.call("StripInstructionalPrefix", s("Translation: Hello"), s("English"), s("번역: 안녕")).to_str() == "Translation: Hello"
        assert mod.call("CleanTranslatedText", s("Line 1<Br>Line 2<Br />Line 3"), s("English"), s("Line 1\nLine 2\nLine 3")).to_str() == "Line 1\nLine 2\nLine 3"

        # GetQualityDefectScore & IsInvalidCleanedOutput (Round 5 signatures)
        markup_only = s("__POT_TAG_A____POT_TAG_B__")
        assert mod.call("GetQualityDefectScore", markup_only, markup_only, s("<i>hi</i>"), ab_toks, ab_parts, s("Korean")) == 90
        assert mod.call("IsInvalidCleanedOutput", markup_only, ab_toks, ab_parts, s("<i>hi</i>"), s("Korean")) is True

        # Cleanly stripped wrapper returns score 0 (NO wasted retry!) vs surviving wrapper (+30)
        empty_toks = ASArray()
        empty_parts = ASArray()
        score_stripped_wrap = mod.call(
            "GetQualityDefectScore", s("Translation: 안녕"), s("안녕"), s("hi"), empty_toks, empty_parts, s("Korean")
        )
        score_surviving_wrap = mod.call(
            "GetQualityDefectScore", s("```\nA\n```\n```\nB\n```"), s("```\nA\n```\n```\nB\n```"), s("hi"), empty_toks, empty_parts, s("Korean")
        )
        assert score_stripped_wrap == 0, f"Expected score 0 for cleanly stripped wrapper, got {score_stripped_wrap}"
        assert mod.call("NeedsQualityRetry", s("Translation: 안녕"), s("안녕"), s("hi"), empty_toks, empty_parts, s("Korean")) is False
        assert score_surviving_wrap == 30 and score_surviving_wrap > score_stripped_wrap

        score_stripped_url = mod.call(
            "GetQualityDefectScore", s("안녕%20하세요"), s("안녕 하세요"), s("hi"), empty_toks, empty_parts, s("Korean")
        )
        score_surviving_url = mod.call(
            "GetQualityDefectScore", s("안녕%20하세요"), s("안녕%20하세요"), s("hi"), empty_toks, empty_parts, s("Korean")
        )
        assert score_stripped_url == 10
        assert score_surviving_url == 30 and score_surviving_url > score_stripped_url

        # Unclosed <think>: preserved in cleaned -> +30 wrapper + +20 unclosed = 50, invalid=True
        cleaned_unclosed = mod.call("CleanTranslatedText", s("안녕<think>oops"), s("Korean"), s("hi"))
        assert cleaned_unclosed.to_str() == "안녕<think>oops"
        assert mod.call("IsInvalidCleanedOutput", cleaned_unclosed, empty_toks, empty_parts, s("hi"), s("Korean")) is True
        score_unclosed_full = mod.call(
            "GetQualityDefectScore", s("안녕<think>oops"), cleaned_unclosed, s("hi"), empty_toks, empty_parts, s("Korean")
        )
        assert score_unclosed_full == 50
        score_unclosed_raw_only = mod.call(
            "GetQualityDefectScore", s("안녕<think>oops"), s("안녕"), s("hi"), empty_toks, empty_parts, s("Korean")
        )
        assert score_unclosed_raw_only == 20

        # End-to-end quality retry: attempt 1 broken multi-fence, attempt 2 clean -> attempt 2 wins
        assert mod.call("ServerLogin", s("http://localhost:1234"), s("")).to_str() == "200 ok"
        mod.host.queue_response(
            200, json.dumps({"choices": [{"message": {"content": "```\nbroken\n```\n```\nfence\n```"}}]})
        )
        mod.host.queue_response(
            200, json.dumps({"choices": [{"message": {"content": "깨끗한 번역"}}]})
        )
        out = mod.call("Translate", s("Clean subtitle"), s("English"), s("Korean")).to_str()
        assert out == "깨끗한 번역", f"Expected clean retry output, got {out!r}"
        assert len(mod.host.requests) == 2

        # End-to-end invalid output rejection (not returned, not cached)
        mod.host.reset()
        mod.call("ClearCache")
        mod.host.queue_response(
            200, json.dumps({"choices": [{"message": {"content": "__POT_TAG_A____POT_TAG_B__"}}]})
        )
        mod.host.queue_response(
            200, json.dumps({"choices": [{"message": {"content": "__POT_TAG_A____POT_TAG_B__"}}]})
        )
        rejected = mod.call("Translate", s("<i>Hello</i>"), s("English"), s("Korean")).to_str()
        assert rejected == "", f"Markup-only output should be rejected, got {rejected!r}"
        assert mod.get("CacheKeys").size() == 0

        # Empty DstLang guard
        mod.host.reset()
        assert mod.call("Translate", s("Hello"), s("English"), s("")).to_str() == ""
        assert len(mod.host.requests) == 0

    def test_send_translation_request() -> None:
        mod.reset()
        header = mod.call("BuildSendHeader")
        assert not header.empty()

        # HTTP 400 and 500 JSON error -> secret redacted in last_error
        for status_code in (400, 500):
            mod.host.reset()
            mod.host.queue_response(
                status_code,
                json.dumps({"error": {"message": "bad key sk-proj-abc123456"}}),
            )
            res = mod.call(
                "SendTranslationRequest",
                s("http://localhost:1234/"),
                header,
                s("sys"),
                s("hello"),
            ).to_str()
            err = mod.get("last_error").to_str()
            assert res == "", f"Expected empty response on HTTP {status_code}, got {res!r}"
            assert f"HTTP {status_code} API error:" in err, f"Unexpected last_error: {err!r}"
            assert "[REDACTED]" in err, f"Expected redaction in last_error: {err!r}"
            assert "sk-proj-abc123456" not in err and "abc123456" not in err, f"Secret leaked in {err!r}"
            assert not mod.host.open_handles, "HTTP handle leak detected!"

        # HTTP 502 non-JSON HTML error and HTTP 502 empty JSON error
        mod.host.reset()
        mod.host.queue_response(502, "<html><body>502 Bad Gateway</body></html>")
        res_502 = mod.call(
            "SendTranslationRequest",
            s("http://localhost:1234/"),
            header,
            s("sys"),
            s("hello"),
        ).to_str()
        err_502 = mod.get("last_error").to_str()
        assert res_502 == ""
        assert err_502 == "HTTP error 502 (non-JSON response).", f"Unexpected 502 HTML error: {err_502!r}"
        assert not mod.host.open_handles

        mod.host.reset()
        mod.host.queue_response(502, "{}")
        res_502_json = mod.call(
            "SendTranslationRequest",
            s("http://localhost:1234/"),
            header,
            s("sys"),
            s("hello"),
        ).to_str()
        err_502_json = mod.get("last_error").to_str()
        assert res_502_json == ""
        assert err_502_json == "HTTP error 502.", f"Unexpected 502 JSON error: {err_502_json!r}"
        assert not mod.host.open_handles

        # Round 5 L2: Empty HTTP body error messages (status=0 vs status=200)
        mod.host.reset()
        mod.host.queue_response(0, "")
        assert mod.call("SendTranslationRequest", s("http://localhost:1234/"), header, s("sys"), s("hello")).to_str() == ""
        assert mod.get("last_error").to_str() == "Empty HTTP response (request timed out or connection failed)."
        assert not mod.host.open_handles

        mod.host.reset()
        mod.host.queue_response(200, "   ")
        assert mod.call("SendTranslationRequest", s("http://localhost:1234/"), header, s("sys"), s("hello")).to_str() == ""
        assert mod.get("last_error").to_str() == "Empty HTTP response (status 200)."
        assert not mod.host.open_handles

        # 1 MiB response cap: 1048576 bytes allowed vs 1048577 bytes rejected
        base_json = b'{"choices":[{"message":{"content":"ok"}}]}'
        exact_1mib = base_json + (b" " * (1048576 - len(base_json)))
        over_1mib = base_json + (b" " * (1048577 - len(base_json)))
        assert len(exact_1mib) == 1048576 and len(over_1mib) == 1048577

        mod.host.reset()
        mod.host.queue_response(200, exact_1mib)
        res_1mib = mod.call(
            "SendTranslationRequest",
            s("http://localhost:1234/"),
            header,
            s("sys"),
            s("hello"),
        ).to_str()
        assert res_1mib == "ok", f"1048576-byte response should succeed, got {res_1mib!r} (err={mod.get('last_error').to_str()!r})"
        assert mod.get("last_error").to_str() == ""
        assert not mod.host.open_handles

        mod.host.reset()
        mod.host.queue_response(200, over_1mib)
        res_over = mod.call(
            "SendTranslationRequest",
            s("http://localhost:1234/"),
            header,
            s("sys"),
            s("hello"),
        ).to_str()
        err_over = mod.get("last_error").to_str()
        assert res_over == "", f"1048577-byte response should be rejected, got {res_over!r}"
        assert "exceeded maximum allowed size" in err_over, f"Unexpected size cap error: {err_over!r}"
        assert not mod.host.open_handles

        # UTF-8 BOM-prefixed JSON HTTP 200 response
        mod.host.reset()
        bom_json = b"\xef\xbb\xbf" + json.dumps(
            {"choices": [{"message": {"content": "BOM 통과"}, "finish_reason": "stop"}]}
        ).encode("utf-8")
        mod.host.queue_response(200, bom_json)
        res_bom = mod.call(
            "SendTranslationRequest",
            s("http://localhost:1234/"),
            header,
            s("sys"),
            s("hello"),
        ).to_str()
        assert res_bom == "BOM 통과", f"BOM JSON response failed: {res_bom!r} (err={mod.get('last_error').to_str()!r})"
        assert mod.get("last_error").to_str() == ""
        assert not mod.host.open_handles

        # Direct URL validation without calling HostOpenHTTP
        invalid_urls = [
            "http://localhost:1234",              # missing trailing /
            "ftp://localhost:1234/",              # non-http(s) scheme
            "http://user:pass@localhost:1234/",   # @ credentials
            "http://localhost:1234/?foo=1",       # query string
            "http://localhost:1234/#frag",        # fragment
        ]
        for bad_url in invalid_urls:
            mod.host.reset()
            res_bad = mod.call(
                "SendTranslationRequest",
                s(bad_url),
                header,
                s("sys"),
                s("hello"),
            ).to_str()
            assert res_bad == "", f"Expected rejection for {bad_url!r}, got {res_bad!r}"
            assert "Server URL is invalid" in mod.get("last_error").to_str(), (
                f"Unexpected error for {bad_url!r}: {mod.get('last_error').to_str()!r}"
            )
            assert len(mod.host.requests) == 0, f"HostOpenHTTP must not be called for {bad_url!r}"

    def test_translate_utf8_lang_writeback_and_debug_mode() -> None:
        mod.reset()
        assert mod.call("ServerLogin", s("http://localhost:1234"), s("")).to_str() == "200 ok"

        # 1. Normal Translate return writes UTF8 to SrcLang & DstLang
        mod.host.queue_response(
            200,
            json.dumps({"choices": [{"message": {"content": "안녕하세요"}, "finish_reason": "stop"}]}),
        )
        src1, dst1 = s("English"), s("Korean")
        out1 = mod.call("Translate", s("Hello"), src1, dst1).to_str()
        assert out1 == "안녕하세요"
        assert src1.to_str() == "UTF8" and dst1.to_str() == "UTF8"
        assert len(mod.host.requests) == 1
        assert not mod.host.open_handles

        # 2. Cache hit return writes UTF8 to SrcLang & DstLang with 0 second HTTP call
        src2, dst2 = s("English"), s("Korean")
        out2 = mod.call("Translate", s("Hello"), src2, dst2).to_str()
        assert out2 == "안녕하세요"
        assert src2.to_str() == "UTF8" and dst2.to_str() == "UTF8"
        assert len(mod.host.requests) == 1, f"Expected 0 second HTTP call on cache hit, got {len(mod.host.requests)}"

        # 3. Markup-only pass-through writes UTF8 to SrcLang & DstLang with 0 HTTP call
        mod.host.reset()
        src3, dst3 = s("English"), s("Korean")
        out3 = mod.call("Translate", s("<i>{\\an8}</i>"), src3, dst3).to_str()
        assert out3 == "<i>{\\an8}</i>"
        assert src3.to_str() == "UTF8" and dst3.to_str() == "UTF8"
        assert len(mod.host.requests) == 0, "Markup-only pass-through must not make HTTP calls"

        # Sanity: DebugMode = false error returns "" without overwriting SrcLang/DstLang
        mod.host.reset()
        mod.host.queue_open_failure()
        src_no_dbg, dst_no_dbg = s("English"), s("Korean")
        out_no_dbg = mod.call("Translate", s("Fail quietly"), src_no_dbg, dst_no_dbg).to_str()
        assert out_no_dbg == ""
        assert src_no_dbg.to_str() == "English" and dst_no_dbg.to_str() == "Korean"

        # 4. Non-empty DebugMode = true error returns write UTF8 to SrcLang & DstLang
        mod.reset()
        mod.set_val("DebugMode", True)

        # 4a. Invalid URL
        mod.set_str("http_url", "ftp://invalid-host")
        mod.set_val("http_url_normalized", False)
        src_url, dst_url = s("English"), s("Korean")
        out_url = mod.call("Translate", s("Hello"), src_url, dst_url).to_str()
        assert out_url.startswith("[LM Studio translator] ") and "Server URL is invalid" in out_url
        assert src_url.to_str() == "UTF8" and dst_url.to_str() == "UTF8"
        assert len(mod.host.requests) == 0

        # 4b. Empty safeDstLang
        assert mod.call("ServerLogin", s("http://localhost:1234"), s("")).to_str() == "200 ok"
        src_dst, dst_dst = s("English"), s("   ")
        out_dst = mod.call("Translate", s("Hello"), src_dst, dst_dst).to_str()
        assert out_dst.startswith("[LM Studio translator] ") and "Target language is missing." in out_dst
        assert src_dst.to_str() == "UTF8" and dst_dst.to_str() == "UTF8"
        assert len(mod.host.requests) == 0

        # 4c. Failed HTTP (HostOpenHTTP returns 0)
        mod.host.reset()
        mod.host.queue_open_failure()
        src_http, dst_http = s("English"), s("Korean")
        out_http = mod.call("Translate", s("Hello"), src_http, dst_http).to_str()
        assert out_http.startswith("[LM Studio translator] ") and "HTTP request failed" in out_http
        assert src_http.to_str() == "UTF8" and dst_http.to_str() == "UTF8"

        # 5. End-to-end DebugMode = true active api_key redaction & <= 512-byte UTF-8-safe capping
        mod.reset()
        secret_key = "live-secret-api-key-987654321"
        assert mod.call("ServerLogin", s("http://localhost:1234"), s("key=" + secret_key)).to_str() == "200 ok"
        mod.set_val("DebugMode", True)
        long_err_msg = f"Invalid credential {secret_key}: " + ("오류상세정보" * 50)
        mod.host.queue_response(500, json.dumps({"error": {"message": long_err_msg}}))

        src_dbg, dst_dbg = s("English"), s("Korean")
        dbg_out = mod.call("Translate", s("Hello"), src_dbg, dst_dbg)
        dbg_bytes = dbg_out.to_bytes()
        dbg_text = dbg_bytes.decode("utf-8")
        assert dbg_text.startswith("[LM Studio translator] "), f"Unexpected debug prefix: {dbg_text!r}"
        assert secret_key not in dbg_text, f"Active api_key leaked in debug subtitle: {dbg_text!r}"
        assert "[REDACTED]" in dbg_text, f"Expected [REDACTED] in debug subtitle: {dbg_text!r}"
        assert len(dbg_bytes) <= 512, f"Debug subtitle exceeded 512 bytes: {len(dbg_bytes)}"
        assert dbg_bytes.endswith(b"..."), f"Expected truncated debug subtitle to end with '...': {dbg_text!r}"
        assert src_dbg.to_str() == "UTF8" and dst_dbg.to_str() == "UTF8"
        assert mod.host.console_opened >= 1
        assert not mod.host.open_handles

    def test_cache_limits_and_clear() -> None:
        mod.reset()
        # Entry > 16384 bytes is skipped
        mod.call("PutCachedTranslation", s("k" * 10000), s("v" * 6385))
        assert mod.get("CacheKeys").size() == 0
        # Entry == 16384 bytes is accepted
        mod.call("PutCachedTranslation", s("k" * 10000), s("v" * 6384))
        assert mod.get("CacheKeys").size() == 1
        assert mod.get("CacheValues").size() == 1
        # ClearCache clears in lockstep
        mod.call("ClearCache")
        assert mod.get("CacheKeys").size() == 0
        assert mod.get("CacheValues").size() == 0

    def test_runtime_semantics() -> None:
        # Verify updated AngelScript runtime semantics directly
        txt = s("abcdef")
        assert txt.substr(-1, 2).to_str() == ""
        assert txt.substr(2, -1).to_str() == "cdef"
        assert txt.substr(2, 0).to_str() == ""
        assert txt.substr(2).to_str() == "cdef"
        assert txt.find(s("a"), -1) == -1
        assert txt.find(s("c"), 2) == 2

        arr = ASIntArray([10, 20])
        arr.insertLast(30)
        assert arr.size() == 3 and arr[2] == 30
        arr[1] = 25
        arr.removeAt(0)
        assert arr.to_list() == [25, 30]
        arr.erase(1)
        assert arr.to_list() == [25]

        # ASString.replace returns replacement count (verified PotPlayer64.dll)
        rep_s = s("aaa")
        assert rep_s.replace(s("a"), s("aa")) == 3 and rep_s.to_str() == "aaaaaa"
        assert rep_s.replace(s("z"), s("x")) == 0 and rep_s.to_str() == "aaaaaa"
        assert rep_s.replace(s(""), s("x")) == 0 and rep_s.to_str() == "aaaaaa"

        # formatUInt parity
        assert _as_format_uint(18446744073709551615).to_str() == "18446744073709551615"
        assert _as_format_uint(255, s("h")).to_str() == "ff"
        assert _as_format_uint(255, s("H"), 4).to_str() == "  FF"
        assert _as_format_uint(42, s("0"), 5).to_str() == "00042"
        assert _as_format_uint(42, s("l"), 5).to_str() == "42   "

        # JsonValue live PotPlayer64.dll (jsoncpp) semantics
        jv_42 = JsonValue(42)
        assert (jv_42.isInt(), jv_42.isInt64(), jv_42.isUInt(), jv_42.isUInt64(), jv_42.asString().to_str()) == (True, True, True, True, "42")
        assert jv_42.asUInt() == 42 and jv_42.asUInt64() == 42 and jv_42.canString() is True
        jv_m7 = JsonValue(-7)
        assert (jv_m7.isInt(), jv_m7.isInt64(), jv_m7.isUInt(), jv_m7.isUInt64(), jv_m7.asString().to_str()) == (True, True, False, False, "-7")
        jv_big_pos = JsonValue(9007199254740993)
        assert (jv_big_pos.isInt(), jv_big_pos.isInt64(), jv_big_pos.isUInt(), jv_big_pos.isUInt64()) == (False, True, False, True)
        jv_big_neg = JsonValue(-9007199254740993)
        assert (jv_big_neg.isInt(), jv_big_neg.isInt64(), jv_big_neg.isUInt(), jv_big_neg.isUInt64()) == (False, True, False, False)
        jv_u64 = JsonValue(18446744073709551615)
        assert (jv_u64.isInt(), jv_u64.isInt64(), jv_u64.isUInt(), jv_u64.isUInt64(), jv_u64.asUInt64()) == (False, False, False, True, 18446744073709551615)
        jv_flt = JsonValue(1.5)
        assert (jv_flt.isDouble(), jv_flt.isFloat(), jv_flt.isNumeric(), jv_flt.asString().to_str(), jv_flt.asFloat(), jv_flt.asDouble()) == (True, True, True, "1.5", 1.5, 1.5)
        assert (JsonValue(True).isBool(), JsonValue(True).asString().to_str(), JsonValue(True).canString()) == (True, "true", True)
        assert (JsonValue(False).isBool(), JsonValue(False).asString().to_str(), JsonValue(False).canString()) == (True, "false", True)
        assert (JsonValue(None).isNull(), JsonValue(None).asString().to_str(), JsonValue(None).canString()) == (True, "", True)
        assert JsonValue({"a": 1}).canString() is False and JsonValue([1]).canString() is False
        assert JsonValue(True).isInt() is False
        assert JsonValue(True).isInt64() is False
        assert JsonValue(True).isUInt() is False
        assert JsonValue(True).isUInt64() is False
        assert JsonValue(True).isFloat() is False
        assert JsonValue(True).isDouble() is False
        assert JsonValue(True).isNumeric() is False
        assert JsonValue(True).isIntegral() is False
        assert JsonValue(2147483647).isInt() is True
        assert JsonValue(-2147483648).isInt() is True
        assert JsonValue(2147483648).isInt() is False
        assert JsonValue(2147483648).isInt64() is True
        assert JsonValue(2147483648).isUInt() is True
        assert JsonValue(2147483648).asInt64() == 2147483648
        assert JsonValue(4294967296).isUInt() is False and JsonValue(4294967296).isUInt64() is True
        assert JsonValue("hi").asString().to_str() == "hi"
        assert JsonValue(3.5).asString().to_str() == "3.5"
        assert JsonValue(None)[s("missing")].isNull() is True
        assert JsonValue(None)[0].isNull() is True
        for bad_access in (
            lambda: JsonValue([1, 2])[s("k")],
            lambda: JsonValue({"a": 1})[0],
            lambda: JsonValue("str")[0],
            lambda: JsonValue(123)[s("k")],
        ):
            raised = False
            try:
                bad_access()
            except AssertionError:
                raised = True
            assert raised, "Expected AssertionError on non-null wrong-container JsonValue indexing"

        # Truncating int division & dividend-signed remainder vs float division
        assert _as_div(-7, 2) == -3 and _as_mod(-7, 2) == -1
        assert _as_div(7, -2) == -3 and _as_mod(7, -2) == 1
        assert _as_div(-7, -2) == 3 and _as_mod(-7, -2) == -1
        assert _as_div(7.0, 2) == 3.5

    def test_round5_markup_and_ass_escapes() -> None:
        mod.reset()

        # M2: Non-HTML angle brackets remain unprotected
        for plain in ("<cough> Excuse me", "<Door slams> Who is there?", "Check if x<y and a>b"):
            toks, parts, ov = ASArray(), ASArray(), Box(False)
            out = mod.call("ProtectMarkup", s(plain), toks, parts, ov).to_str()
            assert ov.v is False
            assert toks.size() == 0 and parts.size() == 0, f"Unexpected protection for {plain!r}: {parts.to_list()}"
            assert out == plain

        # M2: WebVTT <v O'Brien> / <v O'Malley> protected & restored cleanly
        vtt = "<v O'Brien>Hello</v> <v O'Malley>Hi</v>"
        toks, parts, ov = ASArray(), ASArray(), Box(False)
        prot_vtt = mod.call("ProtectMarkup", s(vtt), toks, parts, ov).to_str()
        assert ov.v is False
        assert parts.to_list() == ["<v O'Brien>", "</v>", "<v O'Malley>", "</v>"]
        assert mod.call("RestoreMarkup", s(prot_vtt), toks, parts).to_str() == vtt

        # M2: ASS \N protected, Windows path C:\New\file unprotected, Warning:\N protected, \n/\h protected with {\an8}
        toks, parts, ov = ASArray(), ASArray(), Box(False)
        prot_nl = mod.call("ProtectMarkup", s(r"Line one\NLine two"), toks, parts, ov).to_str()
        assert ov.v is False
        assert parts.to_list() == [r"\N"]
        assert mod.call("RestoreMarkup", s(prot_nl), toks, parts).to_str() == r"Line one\NLine two"

        toks, parts, ov = ASArray(), ASArray(), Box(False)
        prot_path = mod.call("ProtectMarkup", s(r"C:\New\file"), toks, parts, ov).to_str()
        assert ov.v is False
        assert parts.size() == 0 and prot_path == r"C:\New\file"

        toks, parts, ov = ASArray(), ASArray(), Box(False)
        prot_warn = mod.call("ProtectMarkup", s(r"Warning:\N"), toks, parts, ov).to_str()
        assert ov.v is False
        assert parts.to_list() == [r"\N"]
        assert mod.call("RestoreMarkup", s(prot_warn), toks, parts).to_str() == r"Warning:\N"

        toks, parts, ov = ASArray(), ASArray(), Box(False)
        prot_ass = mod.call("ProtectMarkup", s(r"{\an8}Line\nwith\hspace"), toks, parts, ov).to_str()
        assert ov.v is False
        assert parts.to_list() == [r"{\an8}", r"\n", r"\h"]
        assert mod.call("RestoreMarkup", s(prot_ass), toks, parts).to_str() == r"{\an8}Line\nwith\hspace"

    def test_round5_url_encoding_thinking_and_retry_guards() -> None:
        mod.reset()
        empty_toks, empty_parts = ASArray(), ASArray()

        # H5: Turkish percentages & HTTP URLs stay uncorrupted with score 0
        tr_text = "İndirim %20 ve %25"
        tr_orig = "Discount 20% and 25%"
        assert mod.call("ContainsUrlEncodedToken", s(tr_text), s(tr_orig)) is False
        tr_clean = mod.call("CleanTranslatedText", s(tr_text), s("Turkish"), s(tr_orig))
        assert tr_clean.to_str() == tr_text
        assert mod.call("GetQualityDefectScore", s(tr_text), tr_clean, s(tr_orig), empty_toks, empty_parts, s("Turkish")) == 0

        url_text = "Visit https://example.com/my%20file"
        assert mod.call("ContainsUrlEncodedToken", s(url_text), s(url_text)) is False
        url_clean = mod.call("CleanTranslatedText", s(url_text), s("English"), s(url_text))
        assert url_clean.to_str() == url_text
        assert mod.call("GetQualityDefectScore", s(url_text), url_clean, s(url_text), empty_toks, empty_parts, s("English")) == 0

        # H5: New URL-encoded Korean %EC%95%88%EB%85%95 IS detected as invalid
        encoded_ko = "%EC%95%88%EB%85%95"
        assert mod.call("ContainsUrlEncodedToken", s(encoded_ko), s("Hello")) is True
        assert mod.call("IsInvalidCleanedOutput", s(encoded_ko), empty_toks, empty_parts, s("Hello"), s("Korean")) is True

        # H6: Unclosed / mismatched thinking tags rejected even with EnableQualityRetry = false (not returned or cached)
        assert mod.call("ServerLogin", s("http://localhost:1234"), s("")).to_str() == "200 ok"
        mod.set_val("EnableQualityRetry", False)
        mod.host.queue_response(
            200, json.dumps({"choices": [{"message": {"content": "Partial <think>unclosed reasoning"}}]})
        )
        out_h6_a = mod.call("Translate", s("Hello"), s("English"), s("Korean")).to_str()
        assert out_h6_a == "", f"Unclosed <think> should be rejected, got {out_h6_a!r}"
        assert mod.get("CacheKeys").size() == 0
        assert len(mod.host.requests) == 1

        mod.host.reset()
        mod.host.queue_response(
            200, json.dumps({"choices": [{"message": {"content": "Prefix<think>secret</thought>Answer"}}]})
        )
        out_h6_b = mod.call("Translate", s("World"), s("English"), s("Korean")).to_str()
        assert out_h6_b == "", f"Mismatched <think>...</thought> should be rejected, got {out_h6_b!r}"
        assert mod.get("CacheKeys").size() == 0

        # H3 + M6: Conditional placeholder prompt, zero wasted retry on clean wrapper salvage,
        # and retry loop NEVER overwrites a valid ret with an invalid retry
        mod.reset()
        prompt_no_tok = mod.call("BuildSystemPrompt", s("Translate to Korean."), False, False).to_str()
        prompt_with_tok = mod.call("BuildSystemPrompt", s("Translate to Korean."), False, True).to_str()
        assert "__POT_TAG_A__" not in prompt_no_tok
        assert "__POT_TAG_A__" in prompt_with_tok

        assert mod.call("ServerLogin", s("http://localhost:1234"), s("")).to_str() == "200 ok"
        mod.host.queue_response(
            200, json.dumps({"choices": [{"message": {"content": "Translation: 안녕하세요"}}]})
        )
        out_salvaged = mod.call("Translate", s("Hello there"), s("English"), s("Korean")).to_str()
        assert out_salvaged == "안녕하세요", f"Expected '안녕하세요', got {out_salvaged!r}"
        assert len(mod.host.requests) == 1, f"Expected 1 HTTP call (no wasted retry), got {len(mod.host.requests)}"

        # Attempt 1: raw URL-encoded -> cleaned valid ("안녕 하세요"), triggers retry (score 10).
        # Attempt 2: invalid hallucinated placeholder ("안녕 __POT_TAG_Z__") -> MUST NOT overwrite valid ret!
        mod.host.reset()
        mod.call("ClearCache")
        mod.host.queue_response(
            200, json.dumps({"choices": [{"message": {"content": "안녕%20하세요"}}]})
        )
        mod.host.queue_response(
            200, json.dumps({"choices": [{"message": {"content": "안녕 __POT_TAG_Z__"}}]})
        )
        out_keep_valid = mod.call("Translate", s("Good morning"), s("English"), s("Korean")).to_str()
        assert out_keep_valid == "안녕 하세요", f"Valid attempt 1 must be preserved over invalid retry, got {out_keep_valid!r}"
        assert len(mod.host.requests) == 2

    def test_round6_url_encoding_fp_and_tp() -> None:
        fp_cases = [
            ("<i>20%</i> discount -> <i>%20</i> indirim", "<i>20%</i> discount", "__POT_TAG_A__%20__POT_TAG_B__ indirim", "<i>%20</i> indirim"),
            ("<i>20%</i> -> <i>%20</i>", "<i>20%</i>", "__POT_TAG_A__%20__POT_TAG_B__", "<i>%20</i>"),
            ("It grew (20%). -> Büyüdü (%20).", "It grew (20%).", "Büyüdü (%20).", "Büyüdü (%20)."),
            ('"20%" he said. -> "%20" dedi.', '"20%" he said.', '"%20" dedi.', '"%20" dedi.'),
            ("10%-20% of this -> Bunun %10-%20'si", "10%-20% of this", "Bunun %10-%20'si", "Bunun %10-%20'si"),
            ("20% or 21%? -> %20 mi, %21 mi?", "20% or 21%?", "%20 mi, %21 mi?", "%20 mi, %21 mi?"),
            ("20% to 27% -> %20 ila %27", "20% to 27%", "%20 ila %27", "%20 ila %27"),
            ("200% to 210% -> %200 ila %210", "200% to 210%", "%200 ila %210", "%200 ila %210"),
            ("21%-27% -> %21-%27", "21%-27%", "%21-%27", "%21-%27"),
            ("20%-20% -> %20-%20", "20%-20%", "%20-%20", "%20-%20"),
            ("20%/20% -> %20/%20", "20%/20%", "%20/%20", "%20/%20"),
            ("20%+20% -> %20+%20", "20%+20%", "%20+%20", "%20+%20"),
            (
                "<i>20%</i>-<i>20%</i> -> <i>%20</i>-<i>%20</i>",
                "<i>20%</i>-<i>20%</i>",
                "__POT_TAG_A__%20__POT_TAG_B__-__POT_TAG_C__%20__POT_TAG_D__",
                "<i>%20</i>-<i>%20</i>",
            ),
            ("en-dash: 10%–20% of this -> Bunun %10–%20'si", "10%-20% of this", "Bunun %10–%20'si", "Bunun %10–%20'si"),
            ('curly double quotes: “%20” dedi.', '"20%" he said.', "“%20” dedi.", "“%20” dedi."),
            ('guillemets: «%20» dedi.', '"20%" he said.', "«%20» dedi.", "«%20» dedi."),
            ("en-dash range: %20–%21", "20%–21%", "%20–%21", "%20–%21"),
            # Additional typographic punctuation coverage (em-dash, curly single quotes, ±, NBSP)
            ("em-dash: %10—%20", "10%—20%", "%10—%20", "%10—%20"),
            ("curly single quotes: ‘%20’", "'20%'", "‘%20’", "‘%20’"),
            ("plus-minus: ±%20", "±20%", "±%20", "±%20"),
            ("NBSP: \\u00a0%20\\u00a0", " 20% ", "\u00a0%20\u00a0", "\u00a0%20\u00a0"),
            # Spaced Turkish <i>%20</i> must stay False even after removing hasNoSpace gate
            ("spaced <i>20%</i>", "Hello <i>20%</i> world", "Hello __POT_TAG_A__%20__POT_TAG_B__ world", "Hello <i>%20</i> world"),
        ]
        for label, orig, model_out, expected in fp_cases:
            mod.reset()
            assert mod.call("IsLikelyUrlEncodedOutput", s(model_out), s(orig)) is False, f"FP model_out: {label}"
            if expected != model_out:
                assert mod.call("IsLikelyUrlEncodedOutput", s(expected), s(orig)) is False, f"FP expected: {label}"
            cleaned = mod.call("CleanTranslatedText", s(model_out), s("Turkish"), s(orig)).to_str()
            assert cleaned == model_out, f"CleanTranslatedText altered FP ({label}): {cleaned!r} != {model_out!r}"

            assert mod.call("ServerLogin", s("http://localhost:1234"), s("")).to_str() == "200 ok"
            mod.set_val("EnableQualityRetry", True)
            mod.set_val("MaxQualityRetries", 1)
            mod.host.queue_response(200, json.dumps({"choices": [{"message": {"content": model_out}}]}))
            mod.host.queue_response(200, json.dumps({"choices": [{"message": {"content": "RETRY_WAS_CALLED"}}]}))
            out_r6 = mod.call("Translate", s(orig), s("English"), s("Turkish")).to_str()
            assert out_r6 == expected and len(mod.host.requests) == 1, (
                f"Translate FP failed ({label}): out={out_r6!r}, expected={expected!r}, calls={len(mod.host.requests)}"
            )

        tp_cases = [
            ("don%27t%20stop", "멈추지 마", "Korean", "English", "don%27t%20stop", "don't stop"),
            ("Hello%2C%20world%21", "안녕, 세상!", "Korean", "English", "Hello%2C%20world%21", "Hello, world!"),
            ("__POT_TAG_A__Hello%20world__POT_TAG_B__", "<i>안녕 세상</i>", "Korean", "English", "__POT_TAG_A__Hello%20world__POT_TAG_B__", "<i>Hello world</i>"),
            ("<br%20/>", "Line1\nLine2", "Korean", "English", "Line1<br%20/>Line2", "Line1\nLine2"),
            ("foo%20%2520bar", "foo %20bar", "Korean", "English", "foo%20%2520bar", "foo %20bar"),
            ("안녕%20하세요", "Hello", "English", "Korean", "안녕%20하세요", "안녕 하세요"),
            # 5 bridged %20 true positives
            ("Wait.%20Stop.", "잠깐. 멈춰.", "Korean", "English", "Wait.%20Stop.", "Wait. Stop."),
            ("Hello!%20World", "안녕! 세상", "Korean", "English", "Hello!%20World", "Hello! World"),
            ("(Yes)%20No", "(네) 아니오", "Korean", "English", "(Yes)%20No", "(Yes) No"),
            ("Hello,%20world", "안녕, 세상", "Korean", "English", "Hello,%20world", "Hello, world"),
            (
                "__POT_TAG_A__Hello__POT_TAG_B__%20world",
                "<i>안녕</i> 세상",
                "Korean",
                "English",
                "__POT_TAG_A__Hello__POT_TAG_B__%20world",
                "<i>Hello</i> world",
            ),
            # Mixed-space & token-token bridged %20 TPs (Reviewer 2 High H1)
            (
                "__POT_TAG_A__Hello__POT_TAG_B__%20world again",
                "<i>Hello</i> world again",
                "English",
                "English",
                "__POT_TAG_A__Hello__POT_TAG_B__%20world again",
                "<i>Hello</i> world again",
            ),
            (
                "__POT_TAG_A__Hello__POT_TAG_B__%20__POT_TAG_C__world__POT_TAG_D__",
                "<i>Hello</i> <b>world</b>",
                "English",
                "English",
                "__POT_TAG_A__Hello__POT_TAG_B__%20__POT_TAG_C__world__POT_TAG_D__",
                "<i>Hello</i> <b>world</b>",
            ),
            ("Wait.%20Stop now", "Wait. Stop now", "English", "English", "Wait.%20Stop now", "Wait. Stop now"),
            ("Hello,%20world today", "Hello, world today", "English", "English", "Hello,%20world today", "Hello, world today"),
        ]
        for label, orig, src_lang, dst_lang, model_out, expected in tp_cases:
            mod.reset()
            assert mod.call("IsLikelyUrlEncodedOutput", s(model_out), s(orig)) is True, f"TP missed: {label}"
            assert mod.call("ServerLogin", s("http://localhost:1234"), s("")).to_str() == "200 ok"
            mod.set_val("EnableQualityRetry", False)
            mod.host.queue_response(200, json.dumps({"choices": [{"message": {"content": model_out}}]}))
            out_tp = mod.call("Translate", s(orig), s(src_lang), s(dst_lang)).to_str()
            assert out_tp == expected, f"TP decode failed ({label}): got {out_tp!r}, expected {expected!r}"

        mod.reset()
        assert mod.call("IsLikelyUrlEncodedOutput", s("<br%20/>"), s("Line1\nLine2")) is True

    def test_round6_markup_overflow_abort() -> None:
        overflow_input = "<i>x</i>" * 65  # 130 tags > 128 ProtectionTokens

        mod.reset()
        toks, parts, ov = ASArray(), ASArray(), Box(False)
        prot = mod.call("ProtectMarkup", s(overflow_input), toks, parts, ov).to_str()
        assert ov.v is True, f"Expected protectionOverflow=True, got {ov.v!r}"
        assert toks.size() == 0 and parts.size() == 0, (
            f"Expected cleared 0/0 tokens on overflow (R7-M4), got {toks.size()}/{parts.size()}"
        )
        assert prot == "", f"Expected empty string on overflow (R7-M4), got {prot!r}"

        # DebugMode = False: returns "", sets last_error, 0 HTTP calls, not cached
        mod.reset()
        assert mod.call("ServerLogin", s("http://localhost:1234"), s("")).to_str() == "200 ok"
        mod.set_val("DebugMode", False)
        mod.host.queue_response(200, json.dumps({"choices": [{"message": {"content": "SHOULD_NOT_CALL"}}]}))
        src_s, dst_s = s("English"), s("Korean")
        out_silent = mod.call("Translate", s(overflow_input), src_s, dst_s).to_str()
        assert out_silent == "", f"Expected '', got {out_silent!r}"
        assert "too many markup" in mod.get("last_error").to_str()
        assert len(mod.host.requests) == 0
        assert mod.get("CacheKeys").size() == 0 and mod.get("CacheValues").size() == 0

        # DebugMode = True: returns error with "too many markup", UTF8 langs, 0 HTTP calls, not cached
        mod.reset()
        assert mod.call("ServerLogin", s("http://localhost:1234"), s("")).to_str() == "200 ok"
        mod.set_val("DebugMode", True)
        mod.host.queue_response(200, json.dumps({"choices": [{"message": {"content": "SHOULD_NOT_CALL"}}]}))
        src_d, dst_d = s("English"), s("Korean")
        out_dbg = mod.call("Translate", s(overflow_input), src_d, dst_d).to_str()
        assert "too many markup" in out_dbg, f"Expected debug error mentioning 'too many markup', got {out_dbg!r}"
        assert src_d.to_str() == "UTF8" and dst_d.to_str() == "UTF8"
        assert len(mod.host.requests) == 0
        assert mod.get("CacheKeys").size() == 0 and mod.get("CacheValues").size() == 0

    def test_round6_protect_markup_and_ass_perf() -> None:
        mod.reset()
        toks, parts, ov = ASArray(), ASArray(), Box(False)
        evil_ass = "{\\" * 5000
        t0 = time.perf_counter()
        mod.call("ProtectMarkup", s(evil_ass), toks, parts, ov)
        elapsed = time.perf_counter() - t0
        assert elapsed < 1.0, f"ProtectMarkup('{{\\' * 5000) took {elapsed:.3f}s (expected < 1.0s)"
        assert ov.v is False
        assert toks.size() == 0 and parts.size() == 0

        assert mod.call("FindAssTagEnd", s("{\\" + "a" * 3000 + "}"), 0) == -1
        assert mod.call("FindAssTagEnd", s("{\\an8}"), 0) == 5

        # Pre-existing O(N^2) Windows path token rescan regression (Reviewer 1 Medium #2)
        toks_p, parts_p, ov_p = ASArray(), ASArray(), Box(False)
        path_run = "C:\\N" * 1000
        t1 = time.perf_counter()
        mod.call("ProtectMarkup", s(path_run), toks_p, parts_p, ov_p)
        elapsed_p = time.perf_counter() - t1
        assert elapsed_p < 1.0, f"ProtectMarkup('C:\\\\N' * 1000) took {elapsed_p:.3f}s (expected < 1.0s)"
        assert ov_p.v is False and toks_p.size() == 0 and parts_p.size() == 0

    def test_round6_nested_thinking_blocks() -> None:
        mod.reset()
        nested_cases = [
            ("Hello <think><think>inner</think>outer</think> world", "Hello  world"),
            ("Hello <thought><thought>inner</thought>outer</thought> world", "Hello  world"),
            ("Hello <THINK><Think>inner</THINK>outer</think> world", "Hello  world"),
            ("Hello <think><thought>x</thought>y</think> world", "Hello  world"),
        ]
        for raw, expected in nested_cases:
            assert mod.call("StripThinkingBlocks", s(raw)).to_str() == expected, f"Failed nested strip for {raw!r}"
            assert mod.call("HasUnclosedThinkingTag", s(raw)) is False, f"Expected closed for {raw!r}"

        prefill = "reasoning\n</think>\n안녕"
        assert mod.call("CleanTranslatedText", s(prefill), s("Korean"), s("hi")).to_str() == "안녕"
        assert mod.call("HasUnclosedThinkingTag", s(prefill)) is False

        unclosed_cases = [
            ("Hello <think>unclosed", None),
            ("<think>a</thought>", None),
            ("<think><think>inner</think>", None),
            ("<thought>a</think>", None),
            # Cross-nested / mismatched pairs must NOT drop visible text or bypass HasUnclosedThinkingTag
            ("<think>a<thought>b</think>c</thought>d", "c"),
            ("<thought>a</think>b<think>c</thought>d", "b"),
            ("<think>a</thought>b</think>c", "b"),
        ]
        for raw, keep_text in unclosed_cases:
            stripped = mod.call("StripThinkingBlocks", s(raw)).to_str()
            assert mod.call("HasUnclosedThinkingTag", s(raw)) is True, f"Expected unclosed/mismatched for {raw!r}"
            if keep_text is not None:
                assert keep_text in stripped, f"Visible text {keep_text!r} dropped from {raw!r}: {stripped!r}"

        # O(N) perf for deeply nested <think> blocks (cached 4-tag scan indices)
        t0 = time.perf_counter()
        deep_out = mod.call("StripThinkingBlocks", s("<think>" * 5000 + "</think>" * 5000 + "END")).to_str()
        elapsed = time.perf_counter() - t0
        assert deep_out == "END", f"Expected 'END', got {deep_out!r}"
        assert elapsed < 1.0, f"Deep nested StripThinkingBlocks took {elapsed:.3f}s (expected < 1.0s)"

    def test_round6_server_logout_clears_cache() -> None:
        mod.reset()
        cache_key = s("http://localhost:1234/|en|ko|hello")
        mod.call("PutCachedTranslation", cache_key, s("안녕"))
        assert mod.get("CacheKeys").size() == 1 and mod.get("CacheValues").size() == 1
        assert mod.call("GetCachedTranslation", cache_key).to_str() == "안녕"

        mod.set_str("http_url", "http://localhost:1234/")
        mod.set_val("http_url_normalized", True)
        mod.set_str("runtime_model", "qwen")
        mod.set_str("api_key", "sk-lm-secret")
        mod.set_str("last_error", "some error")

        mod.call("ServerLogout")
        assert mod.get("http_url").to_str() == ""
        assert mod.get("http_url_normalized") is False
        assert mod.get("runtime_model").to_str() == ""
        assert mod.get("api_key").to_str() == ""
        assert mod.get("last_error").to_str() == ""
        assert mod.get("CacheKeys").size() == 0
        assert mod.get("CacheValues").size() == 0
        assert mod.call("GetCachedTranslation", cache_key).to_str() == ""

        # Also verify Translate after ServerLogout does not hit cache or reuse cleared credentials/model
        assert mod.call("ServerLogin", s("http://localhost:1234"), s("model=qwen;key=sk-lm-cache")).to_str() == "200 ok"
        mod.set_val("EnableQualityRetry", False)
        mod.host.queue_response(200, json.dumps({"choices": [{"message": {"content": "캐시됨"}}]}))
        mod.host.queue_response(200, json.dumps({"choices": [{"message": {"content": "로그아웃후"}}]}))
        out1 = mod.call("Translate", s("Cache me"), s("English"), s("Korean")).to_str()
        out2 = mod.call("Translate", s("Cache me"), s("English"), s("Korean")).to_str()
        assert out1 == "캐시됨" and out2 == "캐시됨" and len(mod.host.requests) == 1
        assert "sk-lm-cache" in mod.host.requests[0]["header"]
        assert "qwen" in mod.host.requests[0]["post_data"]
        mod.call("ServerLogout")
        assert mod.get("CacheKeys").size() == 0 and mod.get("CacheValues").size() == 0
        out3 = mod.call("Translate", s("Cache me"), s("English"), s("Korean")).to_str()
        assert out3 == "로그아웃후" and len(mod.host.requests) == 2
        assert "sk-lm-cache" not in mod.host.requests[1]["header"]
        assert "qwen" not in mod.host.requests[1]["post_data"]

    def test_round6_trim_whitespace_and_asstring_trim() -> None:
        mod.reset()
        # Real PotPlayer64.dll ASString.Trim() quirk: default "" strips ONLY ' ' (0x20)
        t_default = s(" \t\r\n안녕 \t\r\n")
        r_default = t_default.Trim()
        assert t_default.to_str() == "\t\r\n안녕 \t\r\n"
        assert r_default.to_str() == "\t\r\n안녕 \t\r\n"

        t_explicit = s(" \t\r\n안녕 \t\r\n")
        r_explicit = t_explicit.Trim(" \t\r\n")
        assert t_explicit.to_str() == "안녕"
        assert r_explicit.to_str() == "안녕"

        # TrimWhitespace helper handles space, \t, \r, \n (and leaves \v/\f untouched)
        assert mod.call("TrimWhitespace", s(" \t\r\n안녕 \t\r\n")).to_str() == "안녕"
        assert mod.call("TrimWhitespace", s(" \t\r\n")).to_str() == ""
        assert mod.call("TrimWhitespace", s("")).to_str() == ""
        assert mod.call("TrimWhitespace", s("\vabc\f")).to_str() == "\vabc\f"

        # Callers relying on \t/\r/\n trimming
        assert mod.call("CleanTranslatedText", s("reasoning\n</think>\n안녕"), s("Korean"), s("hi")).to_str() == "안녕"
        assert mod.call("CleanTranslatedText", s("\t\r\n```ko\n안녕\n```\r\n\t"), s("Korean"), s("hi")).to_str() == "안녕"
        assert mod.call("NormalizeBaseUrl", s("\thttp://localhost:1234\r\n")).to_str() == "http://localhost:1234/"
        assert mod.call("SanitizeApiKey", s(" \tsk-test-1234\r\n")).to_str() == "sk-test-1234"
        assert mod.call("ExtractNonEmptyJsonString", JsonValue("\n\t\r ")).to_str() == ""

        # Whitespace-only subtitle returns "" with 0 HTTP calls
        assert mod.call("ServerLogin", s("http://localhost:1234"), s("")).to_str() == "200 ok"
        mod.host.reset()
        mod.host.queue_response(200, json.dumps({"choices": [{"message": {"content": "SHOULD_NOT_CALL"}}]}))
        assert mod.call("Translate", s(" \t\r\n"), s("English"), s("Korean")).to_str() == ""
        assert len(mod.host.requests) == 0

    def test_round7_h1_stray_closing_think_tags() -> None:
        stray_cases = [
            ("<think>ok</think>Hello</think> world", ("Hello", " world")),
            ("<think>ok</think>VISIBLE</think>", ("VISIBLE",)),
            ("<think>ok</think>DROP</thought>KEEP", ("DROP", "KEEP")),
            ("VISIBLE_BEFORE<think>a</think>VISIBLE_MIDDLE</think>AFTER", ("VISIBLE_BEFORE", "VISIBLE_MIDDLE", "AFTER")),
        ]
        for raw, expected_parts in stray_cases:
            mod.reset()
            stripped = mod.call("StripThinkingBlocks", s(raw)).to_str()
            for part in expected_parts:
                assert part in stripped, f"Visible text {part!r} dropped from {raw!r}: {stripped!r}"
            assert mod.call("HasUnclosedThinkingTag", s(raw)) is True, f"Expected unclosed=True for {raw!r}"

            assert mod.call("ServerLogin", s("http://localhost:1234"), s("")).to_str() == "200 ok"
            mod.set_val("EnableQualityRetry", False)
            mod.host.queue_response(200, json.dumps({"choices": [{"message": {"content": raw}}]}))
            out = mod.call("Translate", s("Source line"), s("English"), s("Korean")).to_str()
            assert out == "", f"Stray closing tag output should be rejected for {raw!r}, got {out!r}"
            assert mod.get("CacheKeys").size() == 0 and mod.get("CacheValues").size() == 0

        mod.reset()
        prefill1 = "reasoning\n</think>\n안녕"
        assert mod.call("CleanTranslatedText", s(prefill1), s("Korean"), s("hi")).to_str() == "안녕"
        assert mod.call("HasUnclosedThinkingTag", s(prefill1)) is False

        prefill2 = "pre</think>Hello <think>mid</think> world"
        assert mod.call("StripThinkingBlocks", s(prefill2)).to_str() == "Hello  world"
        assert mod.call("HasUnclosedThinkingTag", s(prefill2)) is False

    def test_round7_h2_cookie_header_redaction() -> None:
        mod.reset()
        cases = [
            ('Cookie: "a=b"; sid=secret123', "Cookie: [REDACTED]"),
            ("Cookie: 'a=b'; sid=secret123", "Cookie: [REDACTED]"),
            ('Set-Cookie: "a=b"; sid=secret123', "Set-Cookie: [REDACTED]"),
            ('Cookie: "a=b"; sid=secret123\nOther: ok', "Cookie: [REDACTED]\nOther: ok"),
            ('{"cookie": "a=b; sid=secret123", "ok": 1}', '{"cookie": "[REDACTED]", "ok": 1}'),
            ('{"error": "Cookie: \\"a=b\\"; sid=secret123"}', '{"error": "Cookie: [REDACTED]"}'),
            ('{"error": "Authorization: Bearer \\"tok1\\"; sid=secret123"}', '{"error": "Authorization: Bearer [REDACTED]"}'),
            ('Cookie: \\"a=b\\"; sid=secret123', 'Cookie: [REDACTED]'),
            ('{\\"cookie\\": \\"a=b; sid=secret123\\", \\"ok\\": 1}', '{\\"cookie\\": \\"[REDACTED]\\", \\"ok\\": 1}'),
        ]
        for raw, expected in cases:
            red1 = mod.call("RedactSecrets", s(raw)).to_str()
            assert "secret123" not in red1, f"Secret leaked in {raw!r} -> {red1!r}"
            assert red1 == expected, f"RedactSecrets({raw!r}) = {red1!r}, expected {expected!r}"
            red2 = mod.call("RedactSecrets", s(red1)).to_str()
            assert red2 == red1, f"Not idempotent on {raw!r}: 1st={red1!r}, 2nd={red2!r}"

    def test_round7_h3_sse_quadratic_parse_guard() -> None:
        mod.reset()
        parse_calls = 0

        class CountingJsonReader(JsonReader):
            def parse(self, text: ASString, out_root: JsonValue) -> bool:
                nonlocal parse_calls
                parse_calls += 1
                return super().parse(text, out_root)

        orig_reader = mod.ns["JsonReader"]
        mod.ns["JsonReader"] = CountingJsonReader
        try:
            evil_sse = "data: {\n" + ("data: " + ("a" * 80) + "\n") * 4000
            out_content, out_err = ASString(), ASString()
            t0 = time.perf_counter()
            ok = mod.call("TryParseSseResponse", s(evil_sse), False, 200, out_content, out_err)
            elapsed = time.perf_counter() - t0
            assert ok is False, f"Incomplete SSE should return False, got {ok!r}"
            assert parse_calls <= 2, f"Expected <= 2 JsonReader.parse calls on incomplete SSE, got {parse_calls}"
            assert elapsed < 2.0, f"SSE quadratic guard took {elapsed:.3f}s (expected < 2.0s)"

            parse_calls = 0
            evil_sse_braces = "data: {\n" + ('data: "a": {"b": 1}\n' * 2000)
            out_content, out_err = ASString(), ASString()
            t1 = time.perf_counter()
            ok_braces = mod.call("TryParseSseResponse", s(evil_sse_braces), False, 200, out_content, out_err)
            elapsed_braces = time.perf_counter() - t1
            assert ok_braces is False, f"Incomplete braced SSE should return False, got {ok_braces!r}"
            assert parse_calls <= 2, f"Expected <= 2 JsonReader.parse calls on braced SSE, got {parse_calls}"
            assert elapsed_braces < 2.0, f"Braced SSE quadratic guard took {elapsed_braces:.3f}s (expected < 2.0s)"

            parse_calls = 0
            evil_sse_bad = "data: {bad}\n" + ("data: \n" * 2000)
            out_content, out_err = ASString(), ASString()
            t2 = time.perf_counter()
            ok_bad = mod.call("TryParseSseResponse", s(evil_sse_bad), False, 200, out_content, out_err)
            elapsed_bad = time.perf_counter() - t2
            assert ok_bad is False, f"Malformed SSE should return False, got {ok_bad!r}"
            assert parse_calls <= 2, f"Expected <= 2 JsonReader.parse calls on malformed SSE, got {parse_calls}"
            assert elapsed_bad < 2.0, f"Malformed SSE quadratic guard took {elapsed_bad:.3f}s (expected < 2.0s)"
        finally:
            mod.ns["JsonReader"] = orig_reader

        # Multi-line JSON containing '}' inside a string literal
        out_content, out_err = ASString(), ASString()
        sse_brace_valid = (
            'data: {"choices":[{"delta":{"content":"brace } ok",\n'
            'data: "role":"assistant"},"finish_reason":"stop"}]}\n'
            "data: [DONE]\n"
        )
        assert mod.call("TryParseSseResponse", s(sse_brace_valid), False, 200, out_content, out_err) is True
        assert out_content.to_str() == "brace } ok" and out_err.to_str() == ""

        # Unseparated single-line SSE JSON chunks
        out_content, out_err = ASString(), ASString()
        sse_single_unsep = (
            'data: {"choices":[{"delta":{"content":"A"}}]}\n'
            'data: {"choices":[{"delta":{"content":"B"},"finish_reason":"stop"}]}\n'
            "data: [DONE]\n"
        )
        assert mod.call("TryParseSseResponse", s(sse_single_unsep), False, 200, out_content, out_err) is True
        assert out_content.to_str() == "AB" and out_err.to_str() == ""

        # Unseparated multi-line SSE JSON chunks
        sse_multi_unsep = (
            'data: {"choices":[\n'
            'data:   {"delta":{"content":"M"}}\n'
            "data: ]}\n"
            'data: {"choices":[{"delta":{"content":"L"},"finish_reason":"stop"}]}\n'
            "data: [DONE]\n"
        )
        assert mod.call("TryParseSseResponse", s(sse_multi_unsep), False, 200, out_content, out_err) is True
        assert out_content.to_str() == "ML" and out_err.to_str() == ""

        # Unseparated event: error after delta chunk
        sse_err_unsep = (
            'data: {"choices":[{"delta":{"content":"partial"}}]}\n'
            "event: error\n"
            "data: upstream failure\n"
        )
        assert mod.call("TryParseSseResponse", s(sse_err_unsep), False, 200, out_content, out_err) is True
        assert out_content.to_str() == "" and "upstream failure" in out_err.to_str()

        # [DONE]-only SSE
        assert mod.call("TryParseSseResponse", s("data: [DONE]\n"), False, 200, out_content, out_err) is True
        assert out_content.to_str() == "" and out_err.to_str() == "No translation content in response."

    def test_round7_m1_unicode_punct_currency_math_fps() -> None:
        chars_3byte = [
            "（", "）", "【", "】", "「", "」", "『", "』", "《", "》", "。", "、",
            "„", "‚", "‹", "›", "−", "≥", "≤", "≈", "€", "…", "•",
        ]
        chars_2byte = ["×", "÷", "£", "¥"]
        assert len(chars_3byte) == 23 and len(chars_2byte) == 4

        for ch in chars_3byte + chars_2byte:
            mod.reset()
            sample_left = f"{ch}%200"
            sample_right = f"a.%20{ch}"
            sample_pair = f"{ch}%20{ch}"
            assert mod.call("IsLikelyUrlEncodedOutput", s(sample_left), s(f"{ch}200")) is False, f"Left FP for {ch!r}"
            assert mod.call("IsLikelyUrlEncodedOutput", s(sample_right), s(f"a.{ch}")) is False, f"Right FP for {ch!r}"
            assert mod.call("IsLikelyUrlEncodedOutput", s(sample_pair), s(f"{ch}20%{ch}")) is False, f"Pair FP for {ch!r}"

            assert mod.call("ServerLogin", s("http://localhost:1234"), s("")).to_str() == "200 ok"
            mod.set_val("EnableQualityRetry", True)
            mod.set_val("MaxQualityRetries", 1)
            mod.host.queue_response(200, json.dumps({"choices": [{"message": {"content": sample_left}}]}))
            mod.host.queue_response(200, json.dumps({"choices": [{"message": {"content": "RETRY_CALLED"}}]}))
            out = mod.call("Translate", s(f"{ch}200"), s("English"), s("Turkish")).to_str()
            assert out == sample_left and len(mod.host.requests) == 1, (
                f"Translate corrupted FP {ch!r}: out={out!r}, calls={len(mod.host.requests)}"
            )

    def test_round7_m2_delimiter_redaction_boundaries() -> None:
        mod.reset()
        cases = [
            ("Invalid key `sk-proj-1234567890abcdef`", "sk-proj-1234567890abcdef", "Invalid key `[REDACTED]`"),
            ("Header `Bearer my-secret-token-12345` failed", "my-secret-token-12345", "Header `Bearer [REDACTED]` failed"),
            # Note: IsSecretDelimiter stops at '>' (does not include '<'), so '</k>' trailing tag is consumed up to '>'.
            ("<k>sk-proj-mysecret123</k>", "sk-proj-mysecret123", "<k>[REDACTED]>"),
            ("err|sk-proj-mysecret123", "sk-proj-mysecret123", "err|[REDACTED]"),
            ("err@sk-proj-mysecret123", "sk-proj-mysecret123", "err@[REDACTED]"),
            ("~sk-proj-mysecret123", "sk-proj-mysecret123", "~[REDACTED]"),
            # Backtick-quoted secret values and keys must be redacted (PR #9 M2 regression fix).
            ("api_key: `SECRETVAL123`", "SECRETVAL123", "api_key: `[REDACTED]`"),
            ("api_key=`SECRETVAL123`", "SECRETVAL123", "api_key=`[REDACTED]`"),
            ("token: `SECRETVAL123`", "SECRETVAL123", "token: `[REDACTED]`"),
            ("token=`SECRETVAL123`", "SECRETVAL123", "token=`[REDACTED]`"),
            ("password: `SECRETVAL123`", "SECRETVAL123", "password: `[REDACTED]`"),
            ("secret=`SECRETVAL123`", "SECRETVAL123", "secret=`[REDACTED]`"),
            ("x-api-key: `SECRETVAL123`", "SECRETVAL123", "x-api-key: `[REDACTED]`"),
            ("Bearer `SECRETVAL123`", "SECRETVAL123", "Bearer `[REDACTED]`"),
            ("Bearer `dXNlcjpwYXNzMTIzNA==`", "dXNlcjpwYXNzMTIzNA==", "Bearer `[REDACTED]`"),
            ("Authorization: Bearer `SECRETVAL123`", "SECRETVAL123", "Authorization: Bearer [REDACTED]"),
            ("Authorization: `Bearer SECRETVAL123`", "SECRETVAL123", "Authorization: [REDACTED]"),
            ("`api_key`: `SECRETVAL123`", "SECRETVAL123", "`api_key`: `[REDACTED]`"),
            ("`token` = `SECRETVAL123`", "SECRETVAL123", "`token` = `[REDACTED]`"),
            ("`api_key`: SECRETVAL123", "SECRETVAL123", "`api_key`: [REDACTED]"),
            ("`Authorization`: `Basic SECRETVAL123`", "SECRETVAL123", "`Authorization`: [REDACTED]"),
            ("`Authorization`: Basic SECRETVAL123", "SECRETVAL123", "`Authorization`: Basic [REDACTED]"),
            ("`Cookie`: `sid=SECRETVAL123; a=1`", "SECRETVAL123", "`Cookie`: [REDACTED]"),
            ('{"err": "api_key: `SECRETVAL123`"}', "SECRETVAL123", '{"err": "api_key: `[REDACTED]`"}'),
            ("api_key: `SECRETVAL123", "SECRETVAL123", "api_key: `[REDACTED]"),
            ("api_key: `secret with spaces`", "secret with spaces", "api_key: `[REDACTED]`"),
        ]
        for raw, secret, expected in cases:
            red1 = mod.call("RedactSecrets", s(raw)).to_str()
            assert secret not in red1, f"Secret leaked in {raw!r} -> {red1!r}"
            assert red1 == expected, f"RedactSecrets({raw!r}) = {red1!r}, expected {expected!r}"
            red2 = mod.call("RedactSecrets", s(red1)).to_str()
            assert red2 == red1, f"Not idempotent on {raw!r}: 1st={red1!r}, 2nd={red2!r}"

        # SSE error event carrying a backtick-quoted secret must also be redacted.
        sse_body = "event: error\ndata: api_key: `SECRETVAL123`\n\n"
        sse_content = s("")
        sse_err = s("")
        assert mod.call("TryParseSseResponse", s(sse_body), False, 200, sse_content, sse_err) is True
        assert "SECRETVAL123" not in sse_err.to_str(), f"SSE error leaked secret: {sse_err.to_str()!r}"
        assert sse_err.to_str() == "API error: api_key: `[REDACTED]`"

    def test_round7_m3_bridged_percent20_tokens_and_colons() -> None:
        mod.reset()
        tp_cases = [
            ("Hello__POT_TAG_A__.__POT_TAG_B__%20world", "Hello<i>.</i> world"),
            ("__POT_TAG_A__Hello__POT_TAG_B__.__POT_TAG_C__%20world", "<i>Hello</i><b>.</b> world"),
            ("Title:%20hello", "Title: hello"),
            ("Hello;%20world", "Hello; world"),
        ]
        for model_out, orig in tp_cases:
            assert mod.call("IsLikelyUrlEncodedOutput", s(model_out), s(orig)) is True, (
                f"Expected bridged %20 TP for {model_out!r}"
            )
        fp_cases = [
            ("Title: %20", "Title: 20%"),
            ("__POT_TAG_A__.__POT_TAG_B__%20world", "<i>.</i> 20% world"),
            ("Oran: %20 artış", "Rate: 20% increase"),
            ("Oran:%20 artış", "Rate: 20% increase"),
            ("%10; %20 artış", "10%; 20% increase"),
        ]
        for model_out, orig in fp_cases:
            assert mod.call("IsLikelyUrlEncodedOutput", s(model_out), s(orig)) is False, (
                f"Expected False for {model_out!r}"
            )

    def test_round7_m4_hardening_regressions() -> None:
        def parse_jv(obj: Any) -> JsonValue:
            jv = JsonValue()
            assert JsonReader().parse(s(json.dumps(obj)), jv)
            return jv

        # Crossed HTML LIFO rejection vs valid reordering
        mod.reset()
        toks = ASArray([s("__POT_TAG_A__"), s("__POT_TAG_B__"), s("__POT_TAG_C__"), s("__POT_TAG_D__")])
        parts = ASArray([s("<b>"), s("<i>"), s("</i>"), s("</b>")])
        crossed = s("__POT_TAG_A____POT_TAG_B__Hello__POT_TAG_D____POT_TAG_C__")
        assert mod.call("HasInvalidProtectedTokens", crossed, toks, parts) is True
        valid_nested = s("__POT_TAG_A____POT_TAG_B__Hello__POT_TAG_C____POT_TAG_D__")
        assert mod.call("HasInvalidProtectedTokens", valid_nested, toks, parts) is False

        assert mod.call("ServerLogin", s("http://localhost:1234"), s("")).to_str() == "200 ok"
        mod.set_val("EnableQualityRetry", False)
        mod.host.queue_response(200, json.dumps({"choices": [{"message": {"content": "__POT_TAG_A____POT_TAG_B__안녕__POT_TAG_D____POT_TAG_C__"}}]}))
        assert mod.call("Translate", s("<b><i>Hello</i></b>"), s("English"), s("Korean")).to_str() == ""
        assert mod.get("CacheKeys").size() == 0

        # Valid reordering still allowed
        mod.reset()
        reorder_toks = ASArray([s("__POT_TAG_A__"), s("__POT_TAG_B__"), s("__POT_TAG_C__"), s("__POT_TAG_D__")])
        reorder_parts = ASArray([s("<i>"), s("</i>"), s("<b>"), s("</b>")])
        reordered = s("__POT_TAG_C__B__POT_TAG_D__ __POT_TAG_A__A__POT_TAG_B__")
        assert mod.call("HasInvalidProtectedTokens", reordered, reorder_toks, reorder_parts) is False

        # uint64 error code + nested error.detail + choices:[null]
        assert mod.call("ExtractErrorObjectMessage", parse_jv({"code": 18446744073709551615})).to_str() == "18446744073709551615"
        assert mod.call("getErrorMessage", parse_jv({"error": {"code": 18446744073709551615}})).to_str() == "18446744073709551615"
        assert mod.call("getErrorMessage", parse_jv({"error": {"detail": [{"msg": "field required"}]}})).to_str() == "field required"
        assert mod.call("getErrorMessage", parse_jv({"error": {"detail": {"message": "nested"}}})).to_str() == "nested"
        assert mod.call("getErrorMessage", parse_jv({"choices": [None], "message": "server exploded"})).to_str() == "server exploded"

        # findContentDepth skips redacted_thinking & summary_text
        assert mod.call(
            "findContent",
            parse_jv({
                "redacted_thinking": {"content": "secret-rt"},
                "summary_text": {"content": "secret-st"},
                "hidden_obj": {"type": "redacted_thinking", "content": "secret-type-rt"},
                "data": {"content": "visible-content"},
            }),
        ).to_str() == "visible-content"

        # SendTranslationRequest rejects /../, /./, //, and trailing /.., /.
        header = mod.call("BuildSendHeader")
        for bad_url in (
            "http://localhost:1234/a/../b/",
            "http://localhost:1234/a/./b/",
            "http://localhost:1234/a//b/",
            "http://localhost:1234/a/..",
            "http://localhost:1234/a/.",
        ):
            mod.host.reset()
            res = mod.call("SendTranslationRequest", s(bad_url), header, s("sys"), s("hi")).to_str()
            assert res == "" and "Server URL is invalid" in mod.get("last_error").to_str(), (
                f"Expected URL rejection for {bad_url!r}, got {res!r} / {mod.get('last_error').to_str()!r}"
            )
            assert len(mod.host.requests) == 0

        # NormalizeBrTags handles <br   />, <br\t/>, mixed case
        assert mod.call("NormalizeBrTags", s("a<br   />b<br\t/>c<BR \t / \t >d")).to_str() == "a\nb\nc\nd"
        assert mod.call("NormalizeBrTags", s("keep <brx> text")).to_str() == "keep <brx> text"

        # last_error cleared on cache hit and non-translatable passthrough
        mod.reset()
        assert mod.call("ServerLogin", s("http://localhost:1234"), s("")).to_str() == "200 ok"
        mod.host.queue_response(200, json.dumps({"choices": [{"message": {"content": "캐시응답"}}]}))
        assert mod.call("Translate", s("Hello cache"), s("English"), s("Korean")).to_str() == "캐시응답"
        mod.set_str("last_error", "stale error before cache hit")
        assert mod.call("Translate", s("Hello cache"), s("English"), s("Korean")).to_str() == "캐시응답"
        assert mod.get("last_error").to_str() == "", f"Expected last_error cleared on cache hit, got {mod.get('last_error').to_str()!r}"

        mod.set_str("last_error", "stale error before passthrough")
        assert mod.call("Translate", s("<i>{\\an8}</i>"), s("English"), s("Korean")).to_str() == "<i>{\\an8}</i>"
        assert mod.get("last_error").to_str() == "", f"Expected last_error cleared on passthrough, got {mod.get('last_error').to_str()!r}"

        # Code-fence ISO casing: dstLang-matched uppercase strips, mismatched English uppercase stays
        fence_no = "```NO\nHello\n```"
        fence_it = "```IT\nHello\n```"
        assert mod.call("StripMarkdownCodeFence", s(fence_no), s("English")).to_str() == "NO\nHello"
        assert mod.call("StripMarkdownCodeFence", s(fence_it), s("English")).to_str() == "IT\nHello"
        assert mod.call("StripMarkdownCodeFence", s("```HI\nThere\n```"), s("English")).to_str() == "HI\nThere"
        assert mod.call("StripMarkdownCodeFence", s("```HE\nLeft\n```"), s("English")).to_str() == "HE\nLeft"
        assert mod.call("StripMarkdownCodeFence", s("```it\nHello\n```"), s("English")).to_str() == "Hello"
        assert mod.call("StripMarkdownCodeFence", s("```KO\n안녕\n```"), s("Korean")).to_str() == "안녕"
        assert mod.call("StripMarkdownCodeFence", s("```IT\nCiao\n```"), s("Italian")).to_str() == "Ciao"

        # Split-cue leading stray closing tag is preserved
        split_toks = ASArray([s("__POT_TAG_A__"), s("__POT_TAG_B__"), s("__POT_TAG_C__")])
        split_parts = ASArray([s("</i>"), s("<i>"), s("</i>")])
        assert mod.call("HasInvalidProtectedTokens", s("__POT_TAG_A__ __POT_TAG_B__Hello__POT_TAG_C__"), split_toks, split_parts) is False

    def test_round7_crossed_markup_and_extended_url_escapes() -> None:
        mod.reset()
        # Crossed HTML pairs must be rejected even when every token appears exactly once.
        toks = ASArray([s("__POT_TAG_A__"), s("__POT_TAG_B__"), s("__POT_TAG_C__"), s("__POT_TAG_D__")])
        parts = ASArray([s("<b>"), s("<i>"), s("</i>"), s("</b>")])
        nested = s("__POT_TAG_A____POT_TAG_B__x__POT_TAG_C____POT_TAG_D__")
        assert mod.call("HasInvalidProtectedTokens", nested, toks, parts) is False
        crossed = s("__POT_TAG_A____POT_TAG_B__x__POT_TAG_D____POT_TAG_C__")
        assert mod.call("HasInvalidProtectedTokens", crossed, toks, parts) is True
        # A pre-existing stray trailing closing tag is preserved (not a crossed pair).
        stray_toks = ASArray([s("__POT_TAG_A__"), s("__POT_TAG_B__"), s("__POT_TAG_C__")])
        stray_parts = ASArray([s("<i>"), s("</i>"), s("</i>")])
        assert mod.call("HasInvalidProtectedTokens", s("__POT_TAG_A__x__POT_TAG_B____POT_TAG_C__"), stray_toks, stray_parts) is False
        assert mod.call("HasInvalidProtectedTokens", s("__POT_TAG_B____POT_TAG_A__"), stray_toks, stray_parts) is True

        # End-to-end: crossed tag output is rejected and not cached; retry disabled keeps 1 request.
        assert mod.call("ServerLogin", s("http://localhost:1234"), s("")).to_str() == "200 ok"
        mod.set_val("EnableQualityRetry", False)
        mod.host.queue_response(
            200,
            json.dumps({"choices": [{"message": {"content": "__POT_TAG_A____POT_TAG_B__번역__POT_TAG_D____POT_TAG_C__"}, "finish_reason": "stop"}]}),
        )
        crossed_out = mod.call("Translate", s("<b><i>Hello</i></b>"), s("English"), s("Korean")).to_str()
        assert crossed_out == "", f"Crossed markup output must be rejected, got {crossed_out!r}"
        assert mod.get("CacheKeys").size() == 0
        assert len(mod.host.requests) == 1

        # Extended URL escapes are detected and decoded, including single escapes in output.
        escape_cases = [
            ("a/b", "a%2Fb"),
            ("a=b", "a%3Db"),
            ("a;b", "a%3Bb"),
            ("1<2>3", "1%3C2%3E3"),
            ("[x]{y}|z", "%5Bx%5D%7By%7D%7Cz"),
            ("a^b_c~d", "a%5Eb%5Fc%7Ed"),
            ("a+b*c-d", "a%2Bb%2Ac%2Dd"),
        ]
        for original, encoded in escape_cases:
            assert mod.call("IsLikelyUrlEncodedOutput", s(encoded), s(original)) is True, (
                f"Expected URL-encoded detection for {encoded!r} against {original!r}"
            )
            assert mod.call("ContainsUrlEncodedToken", s(encoded), s(original)) is True
            cleaned = mod.call("CleanTranslatedText", s(encoded), s("English"), s(original)).to_str()
            assert cleaned == original, f"CleanTranslatedText({encoded!r}) = {cleaned!r}, expected {original!r}"

        # Numeric Turkish percentage forms without hex letters must stay false positives.
        for original, model_out in [
            ("28% of this", "Bunun %28'i"),
            ("22% of users", "%22 kullanıcı"),
            ("25% and 27%", "Bunun %25'i ve %27'si"),
        ]:
            assert mod.call("IsLikelyUrlEncodedOutput", s(model_out), s(original)) is False, (
                f"Unexpected URL-encoding false positive for {model_out!r} against {original!r}"
            )
            cleaned = mod.call("CleanTranslatedText", s(model_out), s("Turkish"), s(original)).to_str()
            assert cleaned == model_out, f"Non-URL output altered: {cleaned!r} != {model_out!r}"

        # Existing literal escapes and URL-contained escapes must not be flagged or corrupted.
        assert mod.call("IsLikelyUrlEncodedOutput", s("a%2Fb"), s("a%2Fb")) is False
        url_text = "Visit https://example.com/a%2Fb"
        assert mod.call("IsLikelyUrlEncodedOutput", s(url_text), s(url_text)) is False
        assert mod.call("CleanTranslatedText", s(url_text), s("English"), s(url_text)).to_str() == url_text

        # Case-insensitive code-fence language tag matching dstLang (e.g. ```KO with Korean) is stripped cleanly.
        assert mod.call("StripMarkdownCodeFence", s("```KO\n안녕\n```"), s("Korean")).to_str() == "안녕"

    def test_round8_redaction_and_sse_hardening():
        mod.reset()
        # R8-H1: preserveAuthScheme on colon and '=' secret keys prevents Bearer/Basic token leaks.
        r8_cases = [
            ("x-api-key: Bearer supersecret123", "x-api-key: Bearer [REDACTED]", ["supersecret123"]),
            ("token: Basic dXNlcjpwYXNz", "token: Basic [REDACTED]", ["dXNlcjpwYXNz"]),
            ("x-api-key=Bearer supersecret123", "x-api-key=Bearer [REDACTED]", ["supersecret123"]),
            ('{"token": "Bearer abc=def=="}', '{"token": "Bearer [REDACTED]"}', ["abc=def=="]),
            ('{"error": "x-api-key: Bearer \\"my secret with spaces\\""}', '{"error": "x-api-key: Bearer \\"[REDACTED]\\""}', ["my secret with spaces"]),
            ('{"error": "Bearer abc=def=="}', '{"error": "Bearer [REDACTED]"}', ["abc=def=="]),
            ('Bearer token = "my secret"', 'Bearer [REDACTED] = "[REDACTED]"', ["my secret"]),
            ("Cookie: sid=abc}; next=xyz>1]2", "Cookie: [REDACTED]", ["abc", "xyz"]),
        ]
        for raw, expected, forbidden in r8_cases:
            red = mod.call("RedactSecrets", s(raw)).to_str()
            assert red == expected, f"RedactSecrets({raw!r}) = {red!r}, expected {expected!r}"
            for secret in forbidden:
                assert secret not in red, f"Secret {secret!r} leaked in {red!r}"
            red2 = mod.call("RedactSecrets", s(red)).to_str()
            assert red2 == red, f"RedactSecrets not idempotent: {red!r} -> {red2!r}"

        # R8-H2: Unclosed escaped quotes inside JSON strings must stop at unescaped closing quote.
        unclosed_dq = '{"err": "Bearer \\"mysecret", "ok": "visible"}'
        red_dq = mod.call("RedactSecrets", s(unclosed_dq)).to_str()
        assert red_dq == '{"err": "Bearer \\"[REDACTED]", "ok": "visible"}', f"Unexpected unclosed \\\" redaction: {red_dq!r}"
        assert "mysecret" not in red_dq and '"ok": "visible"' in red_dq

        unclosed_sq = "{'err': 'Bearer \\'mysecret', 'ok': 'visible'}"
        red_sq = mod.call("RedactSecrets", s(unclosed_sq)).to_str()
        assert red_sq == "{'err': 'Bearer \\'[REDACTED]', 'ok': 'visible'}", f"Unexpected unclosed \\' redaction: {red_sq!r}"
        assert "mysecret" not in red_sq and "'ok': 'visible'" in red_sq

        # R8-H3: Backslash before CR/LF must not skip newline reset in quoteScanPos or quoted value scans.
        bs_nl_dq = '"foo\\\nCookie: sid="a"; next=secret123'
        red_bs_dq = mod.call("RedactSecrets", s(bs_nl_dq)).to_str()
        assert "secret123" not in red_bs_dq, f"Cookie secret leaked after trailing backslash newline: {red_bs_dq!r}"
        assert red_bs_dq == '"foo\\\nCookie: [REDACTED]'

        bs_crlf_sq = "'foo\\\r\nCookie: sid='a'; next=secret456"
        red_bs_sq = mod.call("RedactSecrets", s(bs_crlf_sq)).to_str()
        assert "secret456" not in red_bs_sq, f"Cookie secret leaked after trailing backslash CRLF: {red_bs_sq!r}"
        assert red_bs_sq == "'foo\\\r\nCookie: [REDACTED]"

        bs_nl_val = 'token: "abc\\\nvisible_next_line'
        red_bs_val = mod.call("RedactSecrets", s(bs_nl_val)).to_str()
        assert "abc" not in red_bs_val and "visible_next_line" in red_bs_val, f"Unexpected newline swallow: {red_bs_val!r}"

        # R8-M1: UpdateSseJsonTrack single-line O(N) cached find() on pathological escaped-quote/brace line.
        big_str = '\\"' * 1500
        sse_ok = f'data: {{"pad":"{big_str}","choices":[{{"delta":{{"content":"OK"}}}}]}}\n\ndata: [DONE]\n\n'
        content_out = s("")
        err_out = s("")
        t0 = time.perf_counter()
        ok = mod.call("TryParseSseResponse", s(sse_ok), False, 200, content_out, err_out)
        elapsed = time.perf_counter() - t0
        assert ok is True and content_out.to_str() == "OK" and err_out.to_str() == ""
        assert elapsed < 0.5, f"Pathological single-line SSE took {elapsed:.3f}s (expected < 0.5s)"

        # Single-line pathological unclosed JSON followed by second chunk should stay fast and not leak/crash.
        sse_bad = 'data: {"pad":"' + ('\\"' * 1500) + '\ndata: still_unclosed\n\n'
        content_bad = s("")
        err_bad = s("")
        t1 = time.perf_counter()
        ok_bad = mod.call("TryParseSseResponse", s(sse_bad), False, 200, content_bad, err_bad)
        elapsed_bad = time.perf_counter() - t1
        assert ok_bad is False
        assert elapsed_bad < 0.5, f"Malformed single-line SSE took {elapsed_bad:.3f}s (expected < 0.5s)"

        # R8-H4 (Gemini Helium High audit): even-backslash quoted keys, control-char / JSON-escaped boundaries,
        # repeated key token, non-auth password/secret keys, and <think ...> attribute/whitespace open tags.
        audit_cases = [
            ('\\\\"token\\\\": "secret123"', '\\\\"token\\\\": "[REDACTED]"', ["secret123"]),
            ('foo \\\\"token\\\\": "secret123"', 'foo \\\\"token\\\\": "[REDACTED]"', ["secret123"]),
            ("err\x01Cookie: sid=a; csrf=secret123", "err\x01Cookie: [REDACTED]", ["secret123"]),
            ("err\x01token=secret123", "err\x01token=[REDACTED]", ["secret123"]),
            ("err\x01Bearer secret123", "err\x01Bearer [REDACTED]", ["secret123"]),
            ('"foo\\\x01Cookie: sid="a"; next=secret123', '"foo\\\x01Cookie: [REDACTED]', ["secret123"]),
            ('{"err":"line1\\ntoken=secret123"}', '{"err":"line1\\ntoken=[REDACTED]"}', ["secret123"]),
            ('{"err":"line1\\nCookie: sid=a; csrf=secret123"}', '{"err":"line1\\nCookie: [REDACTED]"}', ["secret123"]),
            ('{"err":"line1\\nBearer secret123"}', '{"err":"line1\\nBearer [REDACTED]"}', ["secret123"]),
            ("token: token: secret123", "token: token: [REDACTED]", ["secret123"]),
            ('{"error": "token: token: secret123"}', '{"error": "token: token: [REDACTED]"}', ["secret123"]),
            (("token: " * 200) + "secret123", ("token: " * 200) + "[REDACTED]", ["secret123"]),
            ('password: "basic supersecret123"', 'password: "[REDACTED]"', ["basic", "supersecret123"]),
            ('secret: "oauth mysecret"', 'secret: "[REDACTED]"', ["oauth", "mysecret"]),
            ('client_secret="bearer topsecret"', 'client_secret="[REDACTED]"', ["bearer", "topsecret"]),
        ]
        for raw, expected, forbidden in audit_cases:
            red = mod.call("RedactSecrets", s(raw)).to_str()
            assert red == expected, f"RedactSecrets({raw!r}) = {red!r}, expected {expected!r}"
            for secret in forbidden:
                assert secret not in red, f"Secret {secret!r} leaked in {red!r}"
            assert mod.call("RedactSecrets", s(red)).to_str() == red, f"Not idempotent: {red!r}"

        # Even preceding backslashes before 'n' in JSON string must NOT be treated as \n boundary.
        even_bs_n = '{"err":"line1\\\\ntoken=keep"}'
        assert mod.call("RedactSecrets", s(even_bs_n)).to_str() == even_bs_n

        # StripThinkingBlocks must strip <think ...> / <thought ...> with spaces/attrs while preserving visible text,
        # and still reject unclosed attribute thinking tags via ContainsThinkingTag.
        for inp, expected in [
            ("Hello<think >reasoning</think>World", "HelloWorld"),
            ('Hello<think id="1">reasoning</think>World', "HelloWorld"),
            ("Hello<thought >reasoning</thought>World", "HelloWorld"),
            ('<think type="x">secret reasoning</think>안녕', "안녕"),
            ('<thought lang="en">hmm</thought>안녕', "안녕"),
        ]:
            stripped = mod.call("StripThinkingBlocks", s(inp)).to_str()
            assert stripped == expected, f"StripThinkingBlocks({inp!r}) = {stripped!r}, expected {expected!r}"
            assert mod.call("ContainsThinkingTag", s(stripped)) is False

        unclosed_attr = 'Hello<think id="1">unclosed reasoning'
        assert mod.call("StripThinkingBlocks", s(unclosed_attr)).to_str() == unclosed_attr
        assert mod.call("ContainsThinkingTag", s(unclosed_attr)) is True

        # R8.2: full-header closeQuote.length()==2 unescaped quote stop + matching closeQuote==openQuote leak fix.
        full_hdr_cases = [
            ('log: \\"authorization: Bearer secret123", "next": "ok"', 'log: \\"authorization: Bearer [REDACTED]", "next": "ok"', ["secret123"]),
            ("log: \\'authorization: Bearer secret123', 'next': 'ok'", "log: \\'authorization: Bearer [REDACTED]', 'next': 'ok'", ["secret123"]),
            ('log: \\"cookie: sid=abc; x=1", "next": "ok"', 'log: \\"cookie: [REDACTED]", "next": "ok"', ["sid=abc"]),
            ('\\"cookie: \\"sid=secret123\\"', '\\"cookie: \\"[REDACTED]\\"', ["secret123"]),
            ('\\"authorization: Basic \\"dXNlcjpwYXNz\\"', '\\"authorization: Basic \\"[REDACTED]\\"', ["dXNlcjpwYXNz"]),
            ('log: \\"cookie: "sid=secret123", "next": "ok"', 'log: \\"cookie: "[REDACTED]", "next": "ok"', ["secret123"]),
            ('log: \\"cookie: "sid=secret123"\\"', 'log: \\"cookie: "[REDACTED]"\\"', ["secret123"]),
            ('\\"authorization: Basic "dXNlcjpwYXNz"', '\\"authorization: Basic "[REDACTED]"', ["dXNlcjpwYXNz"]),
            ('\\"authorization: Basic "dXNlcjpwYXNz"\\"', '\\"authorization: Basic "[REDACTED]"\\"', ["dXNlcjpwYXNz"]),
            ('log: \\"authorization: Basic "dXNlcjpwYXNz", "next": "ok"', 'log: \\"authorization: Basic "[REDACTED]", "next": "ok"', ["dXNlcjpwYXNz"]),
        ]
        for raw, expected, forbidden in full_hdr_cases:
            red = mod.call("RedactSecrets", s(raw)).to_str()
            assert red == expected, f"RedactSecrets({raw!r}) = {red!r}, expected {expected!r}"
            for secret in forbidden:
                assert secret not in red
            assert mod.call("RedactSecrets", s(red)).to_str() == red

        # R8.2: leading \ / \\ before unquoted secrets (without corrupting valid JSON escapes or closing quotes).
        bs_cases = [
            ("token: \\\\secret123", "token: \\\\[REDACTED]", ["secret123"]),
            ("token: \\secret123", "token: \\[REDACTED]", ["secret123"]),
            ("x-api-key: Bearer \\\\secret123", "x-api-key: Bearer \\\\[REDACTED]", ["secret123"]),
            ("x-api-key: Bearer \\secret123", "x-api-key: Bearer \\[REDACTED]", ["secret123"]),
            ('{"error": "x-api-key: Bearer \\\\\\"mysecret\\\\\\""}', '{"error": "x-api-key: Bearer \\\\\\"[REDACTED]"}', ["mysecret"]),
        ]
        for raw, expected, forbidden in bs_cases:
            red = mod.call("RedactSecrets", s(raw)).to_str()
            assert red == expected, f"RedactSecrets({raw!r}) = {red!r}, expected {expected!r}"
            for secret in forbidden:
                assert secret not in red
            assert mod.call("RedactSecrets", s(red)).to_str() == red

        # Valid JSON with \n or trailing \\ before closing " must remain uncorrupted.
        for safe_json in [
            '{"error": "Invalid token: \\nPlease retry"}',
            '{"error": "bad token: \\\\", "next": "ok"}',
        ]:
            assert mod.call("RedactSecrets", s(safe_json)).to_str() == safe_json

        # R8.2: Windows paths glued to ASS overrides or HTML tags must not be split on \N/\n/\h.
        for path_sub in [
            "{\\an8}C:\\New\\file",
            "{\\an8} C:\\New\\file",
            "{\\an8}C:\\net\\home",
            "{\\an8}\\\\server\\new\\home",
            "<i>C:\\New\\file</i>",
        ]:
            toks_p = ASArray()
            parts_p = ASArray()
            ov_p = Box(False)
            prot_p = mod.call("ProtectMarkup", s(path_sub), toks_p, parts_p, ov_p).to_str()
            assert ov_p.v is False
            assert "C:\\New\\file" in prot_p or "C:\\net\\home" in prot_p or "\\\\server\\new\\home" in prot_p, (
                f"Windows path corrupted by ProtectMarkup({path_sub!r}) -> {prot_p!r}"
            )
            assert mod.call("RestoreMarkup", s(prot_p), toks_p, parts_p).to_str() == path_sub

        # Legitimate ASS escapes with overrides must still be protected.
        toks_a = ASArray()
        parts_a = ASArray()
        ov_a = Box(False)
        prot_a = mod.call("ProtectMarkup", s("{\\an8}Hello\\NWorld\\nLine\\hSpace"), toks_a, parts_a, ov_a).to_str()
        assert "\\N" not in prot_a and "\\n" not in prot_a and "\\h" not in prot_a
        assert mod.call("RestoreMarkup", s(prot_a), toks_a, parts_a).to_str() == "{\\an8}Hello\\NWorld\\nLine\\hSpace"

        # R8.2: NormalizeBaseUrl must reject 2048-char URL that would become 2049 chars with trailing '/'.
        url_2048 = "http://example.com/" + ("a" * (2048 - len("http://example.com/")))
        assert len(url_2048) == 2048
        assert mod.call("NormalizeBaseUrl", s(url_2048)).to_str() == ""
        url_2047 = "http://example.com/" + ("a" * (2047 - len("http://example.com/")))
        assert len(mod.call("NormalizeBaseUrl", s(url_2047)).to_str()) == 2048

        # R8.3: Backtick-quoted secret keys/values (PR #11 parity) + cookie=/set-cookie=/bearer:/bearer= rules.
        r83_cases = [
            ("api_key: `SECRETVAL123`", "api_key: `[REDACTED]`", ["SECRETVAL123"]),
            ("api_key=`SECRETVAL123`", "api_key=`[REDACTED]`", ["SECRETVAL123"]),
            ("token: `SECRETVAL123`", "token: `[REDACTED]`", ["SECRETVAL123"]),
            ("token=`SECRETVAL123`", "token=`[REDACTED]`", ["SECRETVAL123"]),
            ("password: `SECRETVAL123`", "password: `[REDACTED]`", ["SECRETVAL123"]),
            ("secret=`SECRETVAL123`", "secret=`[REDACTED]`", ["SECRETVAL123"]),
            ("x-api-key: `SECRETVAL123`", "x-api-key: `[REDACTED]`", ["SECRETVAL123"]),
            ("Bearer `SECRETVAL123`", "Bearer `[REDACTED]`", ["SECRETVAL123"]),
            ("Bearer `dXNlcjpwYXNzMTIzNA==`", "Bearer `[REDACTED]`", ["dXNlcjpwYXNzMTIzNA=="]),
            ("Authorization: Bearer `SECRETVAL123`", "Authorization: Bearer [REDACTED]", ["SECRETVAL123"]),
            ("Authorization: `Bearer SECRETVAL123`", "Authorization: [REDACTED]", ["SECRETVAL123"]),
            ("`api_key`: `SECRETVAL123`", "`api_key`: `[REDACTED]`", ["SECRETVAL123"]),
            ("`token` = `SECRETVAL123`", "`token` = `[REDACTED]`", ["SECRETVAL123"]),
            ("`api_key`: SECRETVAL123", "`api_key`: [REDACTED]", ["SECRETVAL123"]),
            ("`Authorization`: `Basic SECRETVAL123`", "`Authorization`: [REDACTED]", ["SECRETVAL123"]),
            ("`Authorization`: Basic SECRETVAL123", "`Authorization`: Basic [REDACTED]", ["SECRETVAL123"]),
            ("`Cookie`: `sid=SECRETVAL123; a=1`", "`Cookie`: [REDACTED]", ["SECRETVAL123"]),
            ('{"err": "api_key: `SECRETVAL123`"}', '{"err": "api_key: `[REDACTED]`"}', ["SECRETVAL123"]),
            ("api_key: `SECRETVAL123", "api_key: `[REDACTED]", ["SECRETVAL123"]),
            ("api_key: `secret with spaces`", "api_key: `[REDACTED]`", ["secret with spaces"]),
            ("cookie=sid_secret_123&ok=1", "cookie=[REDACTED]&ok=1", ["sid_secret_123"]),
            ('set-cookie="sid=secret_456; Path=/"', 'set-cookie="[REDACTED]"', ["secret_456"]),
            ("bearer: tok_yaml_789", "bearer: [REDACTED]", ["tok_yaml_789"]),
            ('{"bearer": "tok_json_012"}', '{"bearer": "[REDACTED]"}', ["tok_json_012"]),
            ("bearer=tok_query_345&x=1", "bearer=[REDACTED]&x=1", ["tok_query_345"]),
            ("bearer: Bearer SECRET123", "bearer: Bearer [REDACTED]", ["SECRET123"]),
            ("bearer=Bearer SECRET123", "bearer=Bearer [REDACTED]", ["SECRET123"]),
            ("bearer: Basic SECRET123", "bearer: Basic [REDACTED]", ["SECRET123"]),
            ("api_key: `foo\\` token=`SECRET2`", "api_key: `[REDACTED]` token=`[REDACTED]`", ["foo", "SECRET2"]),
            ("api_key: `C:\\path\\` token: `SECRET2`", "api_key: `[REDACTED]` token: `[REDACTED]`", ["path", "SECRET2"]),
        ]
        for raw, expected, forbidden in r83_cases:
            red = mod.call("RedactSecrets", s(raw)).to_str()
            assert red == expected, f"RedactSecrets({raw!r}) = {red!r}, expected {expected!r}"
            for secret in forbidden:
                assert secret not in red
            assert mod.call("RedactSecrets", s(red)).to_str() == red, f"Not idempotent: {red!r}"

        # SSE error event carrying a backtick-quoted secret must also be redacted.
        sse_bt = "event: error\ndata: api_key: `SECRETVAL123`\n\n"
        sse_bt_c = s("")
        sse_bt_e = s("")
        assert mod.call("TryParseSseResponse", s(sse_bt), False, 200, sse_bt_c, sse_bt_e) is True
        assert sse_bt_e.to_str() == "API error: api_key: `[REDACTED]`"

    def test_round84_non_redaction_hardening():
        # M1: DecodeCommonUrlEscapesOutsideHttpUrls must not corrupt http/https URLs when decoding surrounding text.
        orig_url = "Visit https://example.com/a%20b?x=1%262&p=%2520 now"
        ret_url = "Visit https://example.com/a%20b?x=1%262&p=%2520 now%20please"
        cleaned_url = mod.call("CleanTranslatedText", s(ret_url), s("Korean"), s(orig_url)).to_str()
        assert cleaned_url == "Visit https://example.com/a%20b?x=1%262&p=%2520 now please", (
            f"URL was corrupted during URL-escape cleanup: {cleaned_url!r}"
        )

        # M2: Digit-adjacent %20 must not corrupt numeric/percentage output (50%20%, 50%2024),
        # while still decoding genuine digit+word URL escapes (50%20off, 50%20__POT_TAG_A__off).
        c_m2a = mod.call("CleanTranslatedText", s("50%20%"), s("English"), s("50％ と 20％")).to_str()
        assert c_m2a == "50%20%", f"M2a: {c_m2a!r}"
        c_m2b = mod.call("CleanTranslatedText", s("50%2024"), s("English"), s("50% 2000")).to_str()
        assert c_m2b == "50%2024", f"M2b: {c_m2b!r}"
        c_m2c = mod.call("CleanTranslatedText", s("50%20off"), s("English"), s("50% 할인")).to_str()
        assert c_m2c == "50 off", f"M2c: {c_m2c!r}"
        assert mod.call("IsLikelyUrlEncodedOutput", s("50%20__POT_TAG_A__off"), s("50% <i>할인</i>")) is True, "M2d"
        assert mod.call("IsLikelyUrlEncodedOutput", s("50%20__POT_TAG_0__off"), s("50% <i>할인</i>")) is True, "M2e"
        assert mod.call("IsLikelyUrlEncodedOutput", s("50%20__POT_TAG_A__%"), s("50% <i>20%</i>")) is False, "M2f"

        # M3: HTTP 200 responses with valid choices content + top-level message/msg/detail must succeed,
        # while HTTP 200 without choices content (or with explicit error object) still reports API error.
        mod.reset()
        mod.call("ServerLogin", s("http://127.0.0.1:1234"), s("model=test-m"))
        ok_with_msg = '{"choices":[{"message":{"content":"안녕하세요"},"finish_reason":"stop"}],"message":"ok"}'
        mod.host.queue_response(200, ok_with_msg)
        r_m3a = mod.call("SendTranslationRequest", s("http://127.0.0.1:1234/"), s("Content-Type: application/json\r\n"), s("sys"), s("Hello")).to_str()
        assert r_m3a == "안녕하세요", f"M3a: {r_m3a!r} err={mod.get('last_error').to_str()!r}"

        ok_with_detail = '{"choices":[{"message":{"content":"반갑습니다"},"finish_reason":"stop"}],"detail":"deprecated"}'
        mod.host.queue_response(200, ok_with_detail)
        r_m3b = mod.call("SendTranslationRequest", s("http://127.0.0.1:1234/"), s("Content-Type: application/json\r\n"), s("sys"), s("Nice to meet you")).to_str()
        assert r_m3b == "반갑습니다", f"M3b: {r_m3b!r} err={mod.get('last_error').to_str()!r}"

        err_no_choices = '{"detail":"Model not loaded"}'
        mod.host.queue_response(200, err_no_choices)
        r_m3c = mod.call("SendTranslationRequest", s("http://127.0.0.1:1234/"), s("Content-Type: application/json\r\n"), s("sys"), s("Hi")).to_str()
        assert r_m3c == "", f"M3c: {r_m3c!r}"
        assert mod.get("last_error").to_str() == "API error: Model not loaded", f"M3c err={mod.get('last_error').to_str()!r}"

        err_ws_choice = '{"choices":[{"message":{"content":"   "}}],"detail":"blank output"}'
        mod.host.queue_response(200, err_ws_choice)
        r_m3c2 = mod.call("SendTranslationRequest", s("http://127.0.0.1:1234/"), s("Content-Type: application/json\r\n"), s("sys"), s("Hi")).to_str()
        assert r_m3c2 == "", f"M3c2: {r_m3c2!r}"
        assert mod.get("last_error").to_str() == "API error: blank output", f"M3c2 err={mod.get('last_error').to_str()!r}"

        err_explicit = '{"choices":[{"message":{"content":"ignored"}}],"error":{"message":"quota exceeded"}}'
        mod.host.queue_response(200, err_explicit)
        r_m3d = mod.call("SendTranslationRequest", s("http://127.0.0.1:1234/"), s("Content-Type: application/json\r\n"), s("sys"), s("Hi")).to_str()
        assert r_m3d == "", f"M3d: {r_m3d!r}"
        assert mod.get("last_error").to_str() == "API error: quota exceeded", f"M3d err={mod.get('last_error').to_str()!r}"

        sse_ok_msg = (
            'data: {"choices":[{"delta":{"role":"assistant"}}],"message":"ok"}\n\n'
            'data: {"choices":[{"delta":{"content":"안녕"}}],"message":"ok"}\n\n'
            'data: {"choices":[{"delta":{},"finish_reason":"stop"}],"message":"ok"}\n\n'
            'data: [DONE]\n\n'
        )
        sse_c = s("")
        sse_e = s("")
        assert mod.call("TryParseSseResponse", s(sse_ok_msg), False, 200, sse_c, sse_e) is True, "M3e parse"
        assert sse_c.to_str() == "안녕" and sse_e.to_str() == "", f"M3e: c={sse_c.to_str()!r} e={sse_e.to_str()!r}"

        sse_err_empty_choices = 'data: {"choices":[],"detail":"stream aborted"}\n\n'
        sse_c2 = s("")
        sse_e2 = s("")
        assert mod.call("TryParseSseResponse", s(sse_err_empty_choices), False, 200, sse_c2, sse_e2) is True, "M3f parse"
        assert sse_c2.to_str() == "" and sse_e2.to_str() == "API error: stream aborted", f"M3f: c={sse_c2.to_str()!r} e={sse_e2.to_str()!r}"

        # M4: GetOptionValue & ServerLogin use last-match-wins for duplicate option keys.
        assert mod.call("GetOptionValue", s("key=;key=sk-real"), s("key")).to_str() == "sk-real", "M4a"
        assert mod.call("GetOptionValue", s("model=old;model=new"), s("model")).to_str() == "new", "M4b"
        assert mod.call("GetOptionValue", s("key=sk-old;key="), s("key")).to_str() == "", "M4c"
        mod.reset()
        assert mod.call("ServerLogin", s("http://127.0.0.1:1234"), s("key=;key=sk-real;model=old;model=new")).to_str() == "200 ok", "M4d"
        assert mod.get("api_key").to_str() == "sk-real", "M4e"
        assert mod.get("runtime_model").to_str() == "new", "M4f"

        # M5: HasInstructionalWrapper allows literal triple backticks that already exist in originalText,
        # while still rejecting added code-fence wrappers.
        assert mod.call("HasInstructionalWrapper", s("여기서 ```ls```를 사용하세요"), s("Korean"), s("Use ```ls``` here")) is False, "M5a"
        assert mod.call("HasInstructionalWrapper", s("```\n여기서 ls를 사용하세요\n```"), s("Korean"), s("Use ls here")) is True, "M5b"

        # M6: FindHereIsWrapperEnd must not strip "Here is the translator's note: Hurry!" under English safeguard,
        # while still stripping "Here is the translation: Hurry!" and "Here is the translated text: Hurry!".
        c_m6a = mod.call("CleanTranslatedText", s("Here is the translator's note: Hurry!"), s("English"), s("翻訳者のメモ: 急いで！")).to_str()
        assert c_m6a == "Here is the translator's note: Hurry!", f"M6a: {c_m6a!r}"
        c_m6b = mod.call("CleanTranslatedText", s("Here is the translation: Hurry!"), s("English"), s("急いで！")).to_str()
        assert c_m6b == "Hurry!", f"M6b: {c_m6b!r}"
        c_m6c = mod.call("CleanTranslatedText", s("Here is the translated text: Hurry!"), s("English"), s("急いで！")).to_str()
        assert c_m6c == "Hurry!", f"M6c: {c_m6c!r}"

    def test_round85_audit_hardening():
        # H1: findContentDepth skips non-visible reasoning/thinking/thought keys by substring.
        for payload in (
            '{"reasoning_text":{"content":"secret reasoning"}}',
            '{"thinking_content":{"content":"secret thinking"}}',
            '{"thought_process":{"content":"secret thought"}}',
            '{"reasoning_summary":{"content":"leaked summary"}}',
        ):
            jv = JsonValue()
            assert JsonReader().parse(s(payload), jv)
            assert mod.call("findContent", jv).to_str() == "", f"H1 leaked: {payload}"

        # H2: getErrorMessage handles array-shaped root["error"], choice["error"], nested detail arrays, and error.error.
        for payload, expected in (
            ('{"error":[{"message":"Rate limit exceeded"}]}', "Rate limit exceeded"),
            ('{"error":["Invalid model"]}', "Invalid model"),
            ('{"choices":[{"error":[{"message":"Content blocked"}]}]}', "Content blocked"),
            ('{"detail":[["Nested detail error"]]}', "Nested detail error"),
            ('{"error":{"error":{"message":"Double-nested error"}}}', "Double-nested error"),
        ):
            jv = JsonValue()
            assert JsonReader().parse(s(payload), jv)
            got = mod.call("getErrorMessage", jv).to_str()
            assert got == expected, f"H2 {payload}: got {got!r}, expected {expected!r}"

        # M1: RedactSecrets redacts non-Bearer authorization= and proxy-authorization= (unquoted & quoted).
        for raw, expected in (
            ("authorization=my_custom_secret", "authorization=[REDACTED]"),
            ("proxy-authorization=my_proxy_secret", "proxy-authorization=[REDACTED]"),
            ("authorization=Basic dXNlcjpwYXNz", "authorization=Basic [REDACTED]"),
            ('"authorization"="my_secret"', '"authorization"="[REDACTED]"'),
            ("'proxy-authorization'='Basic dXNlcjpwYXNz'", "'proxy-authorization'='Basic [REDACTED]'"),
        ):
            red = mod.call("RedactSecrets", s(raw)).to_str()
            assert red == expected, f"M1 {raw!r}: got {red!r}, expected {expected!r}"
            assert mod.call("RedactSecrets", s(red)).to_str() == red, f"M1 not idempotent: {red!r}"

        # M2: CleanTranslatedText does not double-strip literal ```hello``` when outer fence is stripped.
        nested_cleaned = mod.call("CleanTranslatedText", s("````\n```hello```\n````"), s("Korean"), s("```hello```")).to_str()
        assert nested_cleaned == "```hello```", f"M2 nested fence: {nested_cleaned!r}"

        # M3: FindAssEscapeStart protects \\\N (even preceding backslashes) and \N after closing HTML tag on Windows path,
        # while still preserving Windows paths with {guid} and glued tags.
        toks1, parts1 = ASArray(), ASArray()
        ov1 = Box(False)
        prot1 = mod.call("ProtectMarkup", s("a\\\\\\Nb"), toks1, parts1, ov1).to_str()
        assert not ov1.v and parts1.size() == 1 and parts1[0].to_str() == "\\N", f"M3a: prot={prot1!r} parts={[p.to_str() for p in parts1._items]}"

        toks2, parts2 = ASArray(), ASArray()
        ov2 = Box(False)
        prot2 = mod.call("ProtectMarkup", s("<i>C:\\dir</i>\\NNext"), toks2, parts2, ov2).to_str()
        assert not ov2.v and parts2.size() == 3 and parts2[2].to_str() == "\\N", f"M3b: prot={prot2!r} parts={[p.to_str() for p in parts2._items]}"

        toks3, parts3 = ASArray(), ASArray()
        ov3 = Box(False)
        prot3 = mod.call("ProtectMarkup", s("<i>C:\\New\\file</i>"), toks3, parts3, ov3).to_str()
        assert not ov3.v and parts3.size() == 2 and "C:\\New\\file" in prot3, f"M3c: prot={prot3!r}"

        # M4: Pre-existing misnested HTML in source (<b><i>Hello</b></i>) is accepted when model preserves all tags.
        mod.reset()
        mod.call("ServerLogin", s("http://127.0.0.1:1234"), s("model=test-m"))
        mod.host.queue_response(200, '{"choices":[{"message":{"content":"__POT_TAG_A____POT_TAG_B__안녕__POT_TAG_C____POT_TAG_D__"},"finish_reason":"stop"}]}')
        misnested_out = mod.call("Translate", s("<b><i>Hello</b></i>"), s("English"), s("Korean")).to_str()
        assert misnested_out == "<b><i>안녕</b></i>", f"M4 misnested HTML rejected: {misnested_out!r} err={mod.get('last_error').to_str()!r}"

        # Round 8.5 follow-up 1: shared visitedNodes=2000 budget in recursive error extraction.
        wide_budget_payload = json.dumps({
            "error": [[{} for _ in range(2500)], ["unreachable_past_budget"]],
            "message": "top-level fallback ok",
        })
        jv_wide = JsonValue()
        assert JsonReader().parse(s(wide_budget_payload), jv_wide)
        assert mod.call("getErrorMessage", jv_wide).to_str() == "top-level fallback ok", "wide error array should stop at 2000 nodes and allow top-level message"

        jv_wide_no_msg = JsonValue()
        assert JsonReader().parse(s(json.dumps({"error": [[{} for _ in range(2500)], ["unreachable_past_budget"]]})), jv_wide_no_msg)
        assert mod.call("getErrorMessage", jv_wide_no_msg).to_str() == "", "wide error array without fallback should stop at 2000 nodes"

        # Round 8.5 follow-up 1b: choices share the visitedNodes budget with root["error"].
        shared_choices_payload = json.dumps({
            "error": [{} for _ in range(1500)],
            "choices": [
                {"error": [{} for _ in range(600)]},
                {"error": ["unreachable_choice_error"]},
            ],
        })
        jv_shared = JsonValue()
        assert JsonReader().parse(s(shared_choices_payload), jv_shared)
        assert mod.call("getErrorMessage", jv_shared).to_str() == "", "choices must share visitedNodes budget with root error"

        # Round 8.5 follow-up 1c: direct ExtractErrorDetailMessage respects 2000-node budget.
        jv_detail_budget = JsonValue()
        assert JsonReader().parse(s(json.dumps([[{} for _ in range(2100)], "unreachable_detail"])), jv_detail_budget)
        assert mod.call("ExtractErrorDetailMessage", jv_detail_budget).to_str() == "", "ExtractErrorDetailMessage must stop at 2000 nodes"

        # Round 8.5 follow-up 2: authorization= whitespace, proxy_authorization=, and URL-encoded %3D/%3d redaction.
        for raw, expected in (
            ("authorization = my_secret", "authorization = [REDACTED]"),
            ("authorization\t=\tBasic dXNlcjpwYXNz", "authorization\t=\tBasic [REDACTED]"),
            ("proxy-authorization = my_proxy_secret", "proxy-authorization = [REDACTED]"),
            ('"authorization" = "my_secret"', '"authorization" = "[REDACTED]"'),
            ("proxy_authorization=my_proxy_secret", "proxy_authorization=[REDACTED]"),
            ('"proxy_authorization"="my_proxy_secret"', '"proxy_authorization"="[REDACTED]"'),
            ("'proxy_authorization'='Basic dXNlcjpwYXNz'", "'proxy_authorization'='Basic [REDACTED]'"),
            ("authorization%3Dmy_secret", "authorization%3D[REDACTED]"),
            ("authorization%3dmy_secret", "authorization%3d[REDACTED]"),
            ("proxy-authorization%3Dmy_proxy_secret", "proxy-authorization%3D[REDACTED]"),
            ("proxy_authorization%3Dmy_secret", "proxy_authorization%3D[REDACTED]"),
            ("https://example.com/?a=1&authorization%3Dmy_secret&b=2", "https://example.com/?a=1&authorization%3D[REDACTED]&b=2"),
            ('"authorization"%3D"my_secret"', '"authorization"%3D"[REDACTED]"'),
            ("authorization%3DBasic%20dXNlcjpwYXNz&b=2", "authorization%3D[REDACTED]&b=2"),
            ("authorization%3D", "authorization%3D"),
            ("myauthorization%3Dkeep", "myauthorization%3Dkeep"),
        ):
            red = mod.call("RedactSecrets", s(raw)).to_str()
            assert red == expected, f"R8.5f2 {raw!r}: got {red!r}, expected {expected!r}"
            assert mod.call("RedactSecrets", s(red)).to_str() == red, f"R8.5f2 not idempotent: {red!r}"

        # Round 8.5 follow-up 3: IsWindowsPathTokenSpan stops/clamps before opening HTML tags (<b>, <br>).
        for src, expected_parts in (
            ("C:\\dir<br>\\NNext", ["<br>", "\\N"]),
            ("C:\\dir<b>\\NNext</b>", ["<b>", "\\N", "</b>"]),
            ("C:\\dir\\New<br>\\NNext", ["<br>", "\\N"]),
        ):
            t_arr, p_arr = ASArray(), ASArray()
            ov = Box(False)
            prot = mod.call("ProtectMarkup", s(src), t_arr, p_arr, ov).to_str()
            got_parts = [p.to_str() for p in p_arr._items]
            assert not ov.v and got_parts == expected_parts, f"R8.5f3 {src!r}: prot={prot!r} parts={got_parts!r}"

    runner.check("AngelScript runtime semantics (ASString, ASIntArray, JsonValue, int div/mod)", test_runtime_semantics)
    runner.check("ToAsciiLower (ASCII, Turkish locale safety, UTF-8 passthrough)", test_to_ascii_lower)
    runner.check("SanitizeApiKey & SanitizeHeaderValue (allowlists, NBSP/ZWSP, 4096/8192 caps)", test_sanitize_api_key_and_header)
    runner.check("NormalizeBaseUrl + IsNumericOrHexIpv4LikeHost + IsValidUrlPath", test_normalize_base_url)
    runner.check("/v1/v1 idempotency (ServerLogin -> Translate -> SendTranslationRequest) & OnFinalize", test_v1_v1_idempotency_end_to_end)
    runner.check("HasOption / GetOptionValue / ServerLogin option parsing", test_options_and_server_login)
    runner.check("SanitizeJsonNumber / BuildPostBody (M5 top_p) / EscapeJson", test_json_numbers_and_post_body)
    runner.check("RedactSecrets (H1 Bearer, H2 URL quotes, L1 quoted=, headers, tokens, idempotency)", test_redact_secrets)
    runner.check("RedactAndCapError (512-byte cap, multi-byte UTF-8 boundary safety)", test_redact_and_cap_error)
    runner.check("RedactSecrets 96 KB performance (< 1.0s)", test_redact_secrets_performance)
    runner.check("Response parsing (ExtractContentPart, findContent, M1 errors, finish_reason, H4 SSE)", test_response_parsing)
    runner.check("SendTranslationRequest (HTTP 400/500/502, L2 empty body, 1 MiB cap, BOM, URL guard)", test_send_translation_request)
    runner.check("Translate SrcLang/DstLang UTF8 write-back (normal, cache, markup-only, DebugMode) & debug redaction/cap", test_translate_utf8_lang_writeback_and_debug_mode)
    runner.check("Markup cleanup, M3 pair/hallucination checks, M4 fences/safeguard, quality gate & retry", test_markup_cleanup_and_quality_gate)
    runner.check("Round 5 M2 markup protection (<cough>, WebVTT <v>, ASS \\N/\\n/\\h, Windows path)", test_round5_markup_and_ass_escapes)
    runner.check("Round 5 H5 URL-encoding, H6 unclosed/mismatched thinking, H3/M6 prompt & retry guards", test_round5_url_encoding_thinking_and_retry_guards)
    runner.check("Round 6 H1 URL-encoding Turkish FPs & bridged %20 TPs", test_round6_url_encoding_fp_and_tp)
    runner.check("Round 6 H2 ProtectMarkup overflow abort (>128 fragments)", test_round6_markup_overflow_abort)
    runner.check("Round 6 H3 O(N) ProtectMarkup & FindAssTagEnd 2048-char cap", test_round6_protect_markup_and_ass_perf)
    runner.check("Round 6 M2 nested <think>/<thought> depth tracking & prefill", test_round6_nested_thinking_blocks)
    runner.check("Round 6 M3 direct ServerLogout() clears state & cache", test_round6_server_logout_clears_cache)
    runner.check("Round 6 D1 TrimWhitespace & PotPlayer64.dll ASString.Trim() quirk", test_round6_trim_whitespace_and_asstring_trim)
    runner.check("Round 7 H1 stray closing </think>/</thought> & prefill", test_round7_h1_stray_closing_think_tags)
    runner.check("Round 7 H2 quoted Cookie/Set-Cookie & JSON cookie redaction", test_round7_h2_cookie_header_redaction)
    runner.check("Round 7 H3 SSE quadratic parse guard & unseparated chunks", test_round7_h3_sse_quadratic_parse_guard)
    runner.check("Round 7 M1 23 3-byte & 4 2-byte Unicode punct/currency/math FPs", test_round7_m1_unicode_punct_currency_math_fps)
    runner.check("Round 7 M2 backtick/angle/pipe/at/tilde redaction boundaries", test_round7_m2_delimiter_redaction_boundaries)
    runner.check("Round 7 M3 bridged %20 across tokens & colons/semicolons", test_round7_m3_bridged_percent20_tokens_and_colons)
    runner.check("Round 7 M4 LIFO HTML, uint64 errors, nested detail, URL segments, br tags, last_error, fences", test_round7_m4_hardening_regressions)
    runner.check("Round 7 crossed markup pairs & extended URL escape detection/decoding", test_round7_crossed_markup_and_extended_url_escapes)
    runner.check("Round 8 redaction (preserveAuthScheme, unclosed escapes, backslash-NL) & SSE O(N) track", test_round8_redaction_and_sse_hardening)
    runner.check("Round 8.4 non-redaction hardening (URL decode, %20 digits, HTTP 200 msg, last-match opts, fences, translator's note)", test_round84_non_redaction_hardening)
    runner.check("Round 8.5 audit hardening (findContent reasoning, error arrays, auth=, nested fences, ASS path, misnested HTML)", test_round85_audit_hardening)
    runner.check("PutCachedTranslation 16384-byte limit & ClearCache lockstep", test_cache_limits_and_clear)


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")

    raw_bytes = AS_PATH.read_bytes()
    source_text = raw_bytes.decode("utf-8-sig")

    tokens = tokenize(source_text)
    globals_list, funcs_list = Parser(tokens).parse_program()

    runner = TestRunner()
    run_static_checks(runner, raw_bytes, source_text, tokens, globals_list, funcs_list)

    mod = ASModule(globals_list, funcs_list)
    run_behavioral_checks(runner, mod)

    print(f"\nSummary: {runner.passed} passed, {runner.failed} failed")
    if runner.failures:
        print("\nFailures:")
        for name, msg in runner.failures:
            print(f"  - {name}: {msg}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
