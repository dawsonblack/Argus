defmodule Argus.Assistant.Tools.EvaluateLatex do
  def evaluate_latex(%{"latex" => latex}) when is_binary(latex) do
    with {output, 0} <- System.cmd("python", ["assets/scripts/evaluate_latex.py", latex]),
         {:ok, result} <- Jason.decode(output) do
      result
    else
      _ -> %{"ok" => false, "error" => "Mathematical evaluation failed."}
    end
  rescue
    ErlangError ->
      %{"ok" => false, "error" => "Could not start mathematical engine."}
  end

  def evaluate_latex(_arguments) do
    %{"ok" => false, "error" => "Invalid LaTeX argument."}
  end
end
