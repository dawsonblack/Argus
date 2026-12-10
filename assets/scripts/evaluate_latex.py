import sys
import json
from sympy.parsing.latex import parse_latex


def evaluate_latex(latex):
    return parse_latex(latex, strict=True).doit()


if __name__ == "__main__":
    try:
        result = evaluate_latex(sys.argv[1])
        print(json.dumps({"ok": True, "value": str(result)}))
    except Exception as error:
        print(json.dumps({"ok": False, "error": str(error)}))