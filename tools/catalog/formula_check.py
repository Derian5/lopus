"""Independent evaluator for the small Excel formula subset used by the workbook.

Validates dependencies and recalculation locally without installing Excel or a
spreadsheet package. It is not used to create the workbook's cached values.
"""
import re
from decimal import Decimal, ROUND_HALF_UP

TOKEN = re.compile(r'''\s*(?:
    (?P<string>"(?:[^"]|"")*")|
    (?P<sheet>'(?:[^']|'')+'!\$?[A-Z]+\$?\d+(?::\$?[A-Z]+\$?\d+)?)|
    (?P<cell>\$?[A-Z]+\$?\d+(?::\$?[A-Z]+\$?\d+)?)|
    (?P<number>\d+(?:\.\d+)?)|
    (?P<name>[A-Z_][A-Z0-9_]*)|
    (?P<op><=|>=|<>|[+*/=<>(),&-])
)''', re.X)


def number(value):
    if value is None or value == "":
        return 0.0
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ValueError(f"Not a number: {value!r}")
    return value


class Calculator:
    def __init__(self, cells):
        self.cells = cells
        self.cache = {}
        self.stack = set()
        self.trees = {}

    def clear(self):
        self.cache.clear()

    def get(self, sheet, address):
        address = address.replace("$", "")
        key = sheet, address
        if key in self.cache:
            return self.cache[key]
        value = self.cells.get(key)
        if not hasattr(value, "expression"):
            return value
        if key in self.stack:
            raise ValueError(f"Circular spreadsheet dependency: {key}")
        self.stack.add(key)
        try:
            if value.expression not in self.trees:
                self.trees[value.expression] = Parser(value.expression).parse()
            result = self.evaluate(self.trees[value.expression], sheet)
            self.cache[key] = result
            return result
        finally:
            self.stack.remove(key)

    def evaluate(self, node, sheet):
        kind, *args = node
        if kind == "literal":
            return args[0]
        if kind == "ref":
            target, address = args
            target = target or sheet
            if ":" not in address:
                return self.get(target, address)
            start, end = address.replace("$", "").split(":")
            col, first = re.fullmatch(r"([A-Z]+)(\d+)", start).groups()
            end_col, last = re.fullmatch(r"([A-Z]+)(\d+)", end).groups()
            if col != end_col:
                raise ValueError("Verification supports single-column ranges only")
            return [self.get(target, col+str(row)) for row in range(int(first), int(last)+1)]
        if kind == "binary":
            op, left, right = args
            left, right = self.evaluate(left, sheet), self.evaluate(right, sheet)
            if op == "&": return str(left or "") + str(right or "")
            if op == "=": return left == right
            if op == "<>": return left != right
            a, b = number(left), number(right)
            return {"+":lambda:a+b, "-":lambda:a-b, "*":lambda:a*b, "/":lambda:a/b,
                    "<":lambda:a<b, ">":lambda:a>b, "<=":lambda:a<=b, ">=":lambda:a>=b}[op]()
        name, arguments = args
        if name == "IF":
            return self.evaluate(arguments[1] if self.evaluate(arguments[0], sheet) else arguments[2], sheet)
        if name == "IFERROR":
            try:
                return self.evaluate(arguments[0], sheet)
            except (ZeroDivisionError, ValueError):
                return self.evaluate(arguments[1], sheet)
        values = [self.evaluate(argument, sheet) for argument in arguments]
        if name == "ISNUMBER":
            return isinstance(values[0], (int,float)) and not isinstance(values[0],bool)
        if name == "ROUND":
            return float(Decimal(str(number(values[0]))).quantize(Decimal(1).scaleb(-int(values[1])), rounding=ROUND_HALF_UP))
        if name == "SUMIF":
            criteria, value, amounts = values
            assert len(criteria) == len(amounts)
            return sum(number(amount) for criterion, amount in zip(criteria, amounts) if criterion == value)
        if name == "COUNTIFS":
            columns, criteria = values[0::2], values[1::2]
            assert len({len(column) for column in columns}) == 1
            return sum(all(value == wanted for value, wanted in zip(row, criteria)) for row in zip(*columns))
        if name == "HYPERLINK":
            return values[1]
        if name == "CHAR":
            return chr(int(values[0]))
        if name == "TEXT":
            precision = len(str(values[1]).partition(".")[2])
            text = f"{number(values[0]):.{precision}f}"
            return text.rstrip("0").rstrip(".") if precision else text
        raise ValueError(f"Unsupported formula function: {name}")


class Parser:
    PRECEDENCE = {"=":1, "<>":1, "<":1, ">":1, "<=":1, ">=":1, "&":2, "+":3, "-":3, "*":4, "/":4}

    def __init__(self, text):
        self.tokens = []
        cursor = 0
        while cursor < len(text):
            match = TOKEN.match(text, cursor)
            if not match:
                raise ValueError(f"Invalid formula near {text[cursor:cursor+60]!r}")
            self.tokens.append((match.lastgroup, match.group(match.lastgroup)))
            cursor = match.end()
        self.index = 0

    def pop(self, expected=None):
        token = self.tokens[self.index]
        self.index += 1
        if expected is not None and token[1] != expected:
            raise ValueError(f"Expected {expected}, got {token}")
        return token

    def peek(self):
        return self.tokens[self.index][1] if self.index < len(self.tokens) else None

    def parse(self):
        result = self.expression()
        assert self.index == len(self.tokens)
        return result

    def expression(self, minimum=0):
        kind, token = self.pop()
        if kind == "string":
            left = ("literal", token[1:-1].replace('""','"'))
        elif kind == "number":
            left = ("literal", float(token))
        elif kind in ("sheet","cell"):
            target, address = token.rsplit("!",1) if kind == "sheet" else (None,token)
            left = ("ref", target[1:-1].replace("''", "'") if target else None, address)
        elif token == "(":
            left = self.expression()
            self.pop(")")
        elif token == "-":
            left = ("binary", "-", ("literal",0), self.expression(5))
        elif kind == "name":
            self.pop("(")
            arguments = []
            if self.peek() != ")":
                while True:
                    arguments.append(self.expression())
                    if self.peek() != ",": break
                    self.pop(",")
            self.pop(")")
            left = ("call",token,arguments)
        else:
            raise ValueError(f"Unexpected token: {token}")
        while self.peek() in self.PRECEDENCE and self.PRECEDENCE[self.peek()] >= minimum:
            op = self.pop()[1]
            right = self.expression(self.PRECEDENCE[op]+1)
            left = ("binary",op,left,right)
        return left
