import json
import subprocess
import sys

TIMEOUT_SECONDS = 10


def evaluate_latex(latex):
    from sympy.parsing.latex import parse_latex

    return parse_latex(latex, strict=True).doit()


def run_with_timeout(latex, timeout=TIMEOUT_SECONDS):
    try:
        worker = subprocess.run(
            [sys.executable, __file__, "--worker", latex],
            stdout=subprocess.PIPE,
            timeout=timeout,
            check=True,
        )
        return json.loads(worker.stdout)
    except subprocess.TimeoutExpired:
        return {"ok": False, "status": "timed_out", "error": "Mathematical evaluation timed out."}
    except (OSError, subprocess.CalledProcessError, ValueError):
        return {"ok": False, "error": "Mathematical evaluation failed."}


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--worker":
        try:
            result = {"ok": True, "value": str(evaluate_latex(sys.argv[2]))}
        except Exception as error:
            result = {"ok": False, "error": str(error)}
    else:
        result = run_with_timeout(sys.argv[1])

    print(json.dumps(result))