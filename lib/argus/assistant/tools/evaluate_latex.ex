defmodule Argus.Assistant.Tools.EvaluateLatex do
  require Logger

  def evaluate_latex(%{"latex" => latex}) when is_binary(latex) do
    with {output, 0} <- System.cmd("python", ["assets/scripts/evaluate_latex.py", latex]),
         {:ok, result} <- Jason.decode(output) do
      result
    else
      {:error, reason} ->
        Logger.error("Math engine: invalid JSON response: #{Exception.message(reason)}")
        %{"ok" => false, "error" => "Mathematical evaluation failed."}

      {_output, status} ->
        Logger.error("Math engine: process exited with status #{status}")
        %{"ok" => false, "error" => "Mathematical evaluation failed."}
    end
  rescue
    error in ErlangError ->
      Logger.error("Math engine: could not start process: #{Exception.message(error)}")
      %{"ok" => false, "error" => "Could not start mathematical engine."}
  end

  def evaluate_latex(_arguments) do
    %{"ok" => false, "error" => "Invalid LaTeX argument."}
  end
end
