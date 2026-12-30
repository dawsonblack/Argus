defmodule Argus.Assistant.Tools do
  alias Argus.Assistant.Tools.ControlAppliance
  alias Argus.Assistant.Tools.EvaluateLatex

  def definitions do
    [
      control_appliance_definition(),
      read_appliance_definition(),
      evaluate_math_definition()
    ]
  end

  def control_appliance_definition do
    %{
      "type" => "function",
      "function" => %{
        "name" => "control_appliance",
        "description" =>
          "Execute a write command on an appliance using its exact appliance name, space and command name from the appliance directory. For relative adjustments, read the current value first and supply an absolute target.",
        "parameters" => %{
          "type" => "object",
          "properties" => %{
            "appliance_name" => %{
              "type" => "string",
              "description" => "The exact appliance name from the directory."
            },
            "space" => %{
              "type" => ["string", "null"],
              "description" => "The exact space name from the directory, or null for a whole-home appliance."
            },
            "command" => %{
              "type" => "string",
              "description" => "An exact write command name supported by the appliance."
            },
            "value" => %{
              "type" => ["number", "string", "null"],
              "description" => "The absolute target value, or null for a command that takes no value."
            }
          },
          "required" => ["appliance_name", "space", "command", "value"]
        }
      }
    }
  end

  def read_appliance_definition do
    %{
      "type" => "function",
      "function" => %{
        "name" => "read_appliance",
        "description" =>
          "Retrieve an appliance's current state using its exact appliance name, space and read command name from the appliance directory.",
        "parameters" => %{
          "type" => "object",
          "properties" => %{
            "appliance_name" => %{
              "type" => "string",
              "description" => "The exact appliance name from the directory."
            },
            "space" => %{
              "type" => ["string", "null"],
              "description" => "The exact space name from the directory, or null for a whole-home appliance."
            },
            "command" => %{
              "type" => "string",
              "description" => "An exact read command name supported by the appliance."
            }
          },
          "required" => ["appliance_name", "space", "command"]
        }
      }
    }
  end

  def evaluate_math_definition do
      %{
        "type" => "function",
        "function" => %{
          "name" => "evaluate_math",
          "description" =>
            "Evaluate a mathematical question. Convert the user's requested calculation into valid mathematical LaTeX and call this tool. Use only the mathematical expression itself, with no prose or Markdown.",
          "parameters" => %{
            "type" => "object",
            "properties" => %{
              "latex" => %{
                "type" => "string",
                "description" =>
                  "The mathematical expression to evaluate as valid LaTeX. Do not include dollar signs, Markdown delimiters, prose, or an explanation."
              }
            },
            "required" => ["latex"]
          }
        }
      }
  end

  def execute_tool_calls(tool_calls) do
    Enum.map(tool_calls, fn call ->
      name = get_in(call, ["function", "name"])
      result = execute_tool_call(call)

      {status, detail} = case {name, result} do
        {"control_appliance", %{"ok" => true, "status" => status} = data}
        when status in ["acknowledged", "dispatched"] ->
          {status, appliance_detail(data)}

        {name, %{"ok" => false, "status" => "timed_out", "error" => error}}
        when name in ["control_appliance", "read_appliance", "evaluate_math"] ->
          {"timed_out", error}

        {name, %{"ok" => false, "error" => error}}
        when name in ["control_appliance", "read_appliance", "evaluate_math"] ->
          {"failed", error}

        {"read_appliance", %{"ok" => true} = data} ->
          {"finished", appliance_detail(data)}

        {"evaluate_math", %{"ok" => true, "value" => value}} ->
          {"finished", value}

        {name, _} when name in ["control_appliance", "read_appliance", "evaluate_math"] ->
          {"failed", "Unexpected tool result."}

        _ ->
          {"unavailable", "No matching tool implementation."}
      end

      Map.put(call, "result", %{
        "status" => status,
        "detail" => detail,
        "data" => if(is_map(result), do: result)
      })
    end)
  end

  defp appliance_detail(data) do
    [data["space"], data["appliance"], data["command"], data["value"]]
    |> Enum.reject(&is_nil/1)
    |> Enum.map_join(" · ", fn value -> if is_binary(value), do: value, else: inspect(value) end)
  end

  def execute_tool_call(%{
        "function" => %{
          "name" => "control_appliance",
          "arguments" => arguments
        }
      }) do
    arguments
    |> ControlAppliance.control_appliance("house")
    |> IO.inspect(label: "CONTROL APPLIANCE RESULT")
  end

  def execute_tool_call(%{
        "function" => %{
          "name" => "read_appliance",
          "arguments" => arguments
        }
      }) do
    ControlAppliance.read_appliance(arguments, "house")
  end

  def execute_tool_call(%{
        "function" => %{
          "name" => "evaluate_math",
          "arguments" => arguments
        }
      }) do
    EvaluateLatex.evaluate_latex(arguments)
  end

  def execute_tool_call(%{
        "function" => %{
          "name" => name
        }
      }) do
    %{"ok" => false, "error" => "No matching tool implementation: #{name}."}
  end

  def execute_tool_call(_), do: %{"ok" => false, "error" => "Invalid tool call."}
end
