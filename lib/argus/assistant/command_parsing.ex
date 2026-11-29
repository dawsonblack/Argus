defmodule Argus.Assistant.CommandParsing do
  alias Argus.Assistant.LLM

  ## this file can soon be deleted, I'm keeping it for now because tool calling may require a self call of the assistant or something idk
  def parse_message(message) do
    {
      :no_intent_just_direct_prompt,
      LLM.prompt_argus_llm(message)
    }
  end

  #home is assumed to be known. A command will be accepted if
  # 1. space, device, and command are known
  # 2. space and device are known and device only has one command
  # 3. space and command are known and command is unique to space
  # 4. device and command are known and device is unique to home
end
