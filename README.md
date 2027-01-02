# Argus

Argus is a local smart home platform built by [Dawson Black](https://github.com/dawsonblack). Control Bluetooth and Zigbee devices from a Phoenix LiveView dashboard or ask a local language model to operate them through the same Elixir command pipeline.

**Milestone · 0.2.0** · [Run locally](#run-locally) · [Architecture](#architecture) · [Testing](#testing) · [Rights](#copyright-and-permissions)

> “Dim the living room chandelier to 50%.”

With a chandelier configured with a brightness slider cell, Argus can look up its `brightness` command, translate 50% into Zigbee level 127, and send the request to the coordinator. The dashboard tracks what you **requested** separately from what the light **reported**. That distinction matters when a device is slow, offline, or changed at the wall.

## What you can do

| View | Purpose |
| --- | --- |
| `/homes` | View, create, and enter homes. |
| `/homes/:slug` | Manage a home, create spaces, and navigate between them. |
| `/homes/:home_slug/:space_slug` | Manage a space, add appliances (not fully configured), and control connected devices while monitoring their reported state. |
| `/chat` | Interact with the LLM-powered Argus assistant and explore conversation history, make requests, and view their results. |
| `/settings` | Adjust shared assistant, Ollama, and appliance-control preferences. |

The [router](lib/argus_web/router.ex) also exposes read-only JSON routes under `/api/homes` for retrieving stored home, space, appliance, and command information.

**Current limits.** The dashboard supports multiple homes. Chat uses a shared conversation and targets the home with slug `house`. Each appliance tool call addresses one appliance. Give commands of the same direction distinct names within an appliance, even across cells, so the assistant can resolve them unambiguously. Model choices can vary, especially when several devices have similar names. Include the space in a request.

## Run locally

These instructions are for the owner and authorized developers. Start with a fresh development database and the device workers disabled. You can explore the web interface without Python, Ollama, or physical devices, then enable the services you need.

### 1. Prepare the development environment

Install Git, Elixir with Mix and compatible Erlang/OTP, and PostgreSQL. [Mix](mix.exs) declares Elixir `~> 1.14`. Start PostgreSQL before running the setup commands.

Clone the repository and run the remaining commands from its root.

```sh
git clone https://github.com/dawsonblack/Argus.git
cd Argus
mix local.hex --force
mix local.rebar --force
```

In [config/dev.exs](config/dev.exs), configure the `Argus.Repo` credentials for a local PostgreSQL role that can create `argus_dev`, or create that database in advance. Replace the machine-specific `http:` option **inside the existing endpoint configuration** with:

```elixir
http: [ip: {127, 0, 0, 1}, port: 4000],
```

Add the following separate setting at the top level of the same file.

```elixir
config :argus, :start_device_workers, false
```

> [!WARNING]
> Keep the development server on loopback. The browser and API routes have no sign-in requirement, and development origin checking is disabled. Anyone with access may be able to view household data or control connected devices.

### 2. Start with an empty home

```sh
mix deps.get
mix ecto.create
mix ecto.migrate
mix assets.setup
mix assets.build
mix phx.server
```

Open [the homes page](http://127.0.0.1:4000/homes). Create a home named **House** with a placeholder address, then add a space named **Living Room**. Refresh the page to verify persistence. The home name matters because the assistant currently targets the slug `house`. With device workers disabled, appliance requests can time out.

> [!CAUTION]
> Skip `mix setup` and `mix ecto.reset`: their setup alias expects `priv/repo/seeds.exs`, which is absent. Both [home_seeds.exs](priv/repo/home_seeds.exs) and [decoy_home_seeds.exs](priv/repo/decoy_home_seeds.exs) replace all homes, spaces, appliances, cells, and commands. [message_seeds.exs](priv/repo/message_seeds.exs) clears chat history and associated tool calls.

To populate a sample house instead of creating one manually, stop Phoenix and run the decoy seed script with device workers disabled:

```sh
mix run --no-start priv/repo/decoy_home_seeds.exs
```

The decoy script uses synthetic device addresses and creates switch and slider cells, including lock and door switches with device-specific labels. To interact with the sample devices, remove the `:start_device_workers, false` override from `config/dev.exs`, and enable the development simulator.

```sh
mix phx.server --simulate
```

Simulation replaces both hardware workers for that server run. It supports the demo Zigbee on/off and level commands, humidity sensor reads, and Bluetooth noise-maker-style power and volume commands, with state stored in memory and reset on restart. It also responds to the assistant's reads and writes. No physical devices are contacted. The flag is available only in development. Simulation is off by default: stop Phoenix and run `mix phx.server` without the flag to use real workers. If you seeded decoys, restore your real appliance configuration before restarting with real workers.

### 3. Enable the local assistant

Install and start [Ollama](https://ollama.com/), then download the default model.

```sh
ollama pull qwen3:8b
```

Argus calls `http://localhost:11434/api/chat` by default with an 8,192-token context window. The port remains configured through the application environment in [config/config.exs](config/config.exs). In [Settings](http://127.0.0.1:4000/settings), you can change the maximum model calls per request, number of past messages, and thinking on/off. The Advanced settings section contains the Ollama model, context size, and request timeouts. Settings are persisted in PostgreSQL and take effect without a restart. Assistant/model preferences are read at the start of each request; the device timeout preference is read when used. Before the first save, model and context defaults come from the application configuration. Thinking requires a compatible Ollama model and may increase response time.

Open [chat](http://127.0.0.1:4000/chat) and send a message. Asking which appliances are available should use the directory for the home you created. An empty home has no configured appliances.

### 4. Prepare Python for math and device communication

Install a Python 3 version compatible with the packages in [requirements.txt](requirements.txt). Create a virtual environment and activate it in the same shell that runs Phoenix.

**Windows (PowerShell)**

```powershell
python -m venv venv
.\venv\Scripts\Activate.ps1
python -m pip install -r requirements.txt
```

**Linux or macOS**

```sh
python3 -m venv venv
source venv/bin/activate
python -m pip install -r requirements.txt
```

The device workers and math tool invoke `python` by name, so ensure that command resolves to the activated environment. If Phoenix was already running, restart it from that environment. The [math script](assets/scripts/evaluate_latex.py) uses SymPy and works with device workers disabled.

### 5. Configure physical appliances

Stop Phoenix before configuring or pairing devices. Adding a device to the database does not pair it or define its supported commands; device configuration is currently performed through code.

#### Zigbee

Connect a compatible Zigbee coordinator and set `SERIAL_PORT`, `BAUDRATE`, and `RADIO_TYPE` at the top of [zigbee_daemon.py](assets/scripts/zigbee_daemon.py). The defaults are COM3, 115200 baud, and EZSP. Use the settings required by your coordinator.

Pairing requires a coordinator database named `zigbee.db` in the repository root. The file is not committed to Git. For a fresh installation, initialize the coordinator by running the daemon directly from the repository root:

```sh
python assets/scripts/zigbee_daemon.py
```

Wait for the JSON message `{"connection": "connected"}`. Close the daemon's input cleanly (Ctrl+D on Linux/macOS, or Ctrl+Z followed by Enter in a Windows console) and verify that `zigbee.db` exists before proceeding. Back up an existing coordinator database before changing network configuration.

With Phoenix and the daemon stopped, run the pairing utility and put the appliance into pairing mode.

```sh
python assets/scripts/pair_zigbee.py --port COM3 --seconds 120
```

Replace COM3 with your coordinator's serial path. The pairing utility currently hardcodes 115200 baud and EZSP; if you changed either daemon setting, update the matching values in [pair_zigbee.py](assets/scripts/pair_zigbee.py) too. The pairing utility prints device identifiers, endpoints, and supported clusters. Record the identifier and command information needed for your appliance.

#### Bluetooth LE

Find the device identifier recognized by your operating system, the GATT characteristic UUIDs for its supported operations, and any required lifecycle handshake. The Bluetooth daemon uses Bleak. The noise maker in [home_seeds.exs](priv/repo/home_seeds.exs) illustrates device-specific Bluetooth commands, handshakes, and read pipelines.

#### Register appliances and commands in PostgreSQL

Keep the device workers disabled while registering appliances. Start the Elixir interactive shell from the repository root with `iex -S mix` (on Windows PowerShell, use `iex.bat -S mix`).

For example, the following registers an on/off Zigbee light in the Living Room and creates a switch cell with its three required commands. Replace `YOUR_DEVICE_IEEE_ADDRESS` with the actual identifier, and use this command mapping only if the device supports the On/Off cluster (6) at endpoint 1.

```elixir
alias Argus.Homes

home = Homes.get_home_by_slug("house")
space = Homes.get_space_by_slug(home, "living-room")

{:ok, light} = Homes.create_appliance(space, %{
  name: "Example Light",
  mac_address: "YOUR_DEVICE_IEEE_ADDRESS",
  protocol: "zigbee"
})

{:ok, _cell} = Homes.create_appliance_cell(light, %{type: "switch"}, [
  %{
    name: "on",
    role: "activate",
    command_type: "write",
    cluster: 6,
    endpoint: 1,
    command: [["static", 1]]
  },
  %{
    name: "off",
    role: "deactivate",
    command_type: "write",
    cluster: 6,
    endpoint: 1,
    command: [["static", 0]]
  },
  %{
    name: "power",
    role: "activation_state",
    command_type: "read",
    cluster: 6,
    endpoint: 1,
    attribute: 0,
    command: [["lookup", [[0, "off"], [1, "on"], [false, "off"], [true, "on"]]]]
  }
])
```

Use [Argus.Homes](lib/argus/homes.ex) to register other appliances under a home or space. Add a slider cell for adjustable values, or use `Homes.create_appliance_command/2` for standalone reads, writes, and lifecycle commands. Bluetooth commands use characteristic UUIDs instead of Zigbee endpoints and clusters. Consult the hardware-specific examples in the home seed script and the command pipeline example below.

Exit the interactive shell, remove the `:start_device_workers, false` override from `config/dev.exs`, then run `mix phx.server` from the activated Python environment. This enables both the Bluetooth supervisor and Zigbee worker; the current startup configuration assumes the coordinator is available. Restart Phoenix after adding or changing device records because workers discover their registered appliances at startup.

Open the relevant space and verify that a configured appliance can report its state and respond to a command. Pairing, registration, and command definitions must all be correct for device control to work.

## Architecture

Argus has two entry points for controlling devices. The web interface sends commands through LiveView, while the assistant uses tools selected by its language model. Both paths use the same command pipeline.

### Where to start

| To understand | Start with |
| --- | --- |
| Application startup and supervision | [Argus.Application](lib/argus/application.ex) |
| Assistant behavior and the conversation loop | [Argus.Assistant](lib/argus/Assistant.ex) |
| Ollama integration and tool execution | [LLM](lib/argus/assistant/llm.ex) and [Tools](lib/argus/assistant/tools.ex) |
| Direct appliance controls | [SpaceLive](lib/argus_web/live/space_live.ex) and [ApplianceLive](lib/argus_web/live/appliance_live.ex) |
| Appliance cell contracts | [CellTypes](lib/argus/homes/cell_types.ex) and [ApplianceCell](lib/argus/homes/appliance_cell.ex) |
| Device command processing | [CommandPipeline](lib/argus/device_communication/command_pipeline.ex) |
| Physical device communication | [Device workers](lib/argus/device_communication/) and [Python scripts](assets/scripts/) |
| Domain model and persistence | [Homes](lib/argus/homes.ex), [Chat](lib/argus/chat.ex), and [Repo](lib/argus/repo.ex) |

### Assistant architecture

```mermaid
flowchart TD
    Chat["ChatLive"] <-->|chat:global| Assistant["Assistant GenServer"]
    Assistant <--> LLM["LLM interface"]
    LLM <-->|HTTP| Ollama["Ollama"]
    LLM <--> Tools["Tool dispatcher"]
    Tools --> Appliance["Appliance tools"]
    Tools --> Math["Math tool"]
    Appliance <-->|Read or write| Pipeline["CommandPipeline"]
```

### Device communication architecture

```mermaid
flowchart TD
    UI["SpaceLive + appliance controls"]
    Tools["Assistant appliance tools"]

    UI -->|Async reads and writes| Pipeline["CommandPipeline"]
    Tools <-->|Sync reads and writes| Pipeline

    Pipeline <-->|Commands and correlated results| Bus["Phoenix PubSub"]
    Bus -->|State reports| UI

    Bus <--> BLE["Bluetooth workers"]
    Bus <--> ZB["Zigbee worker"]

    BLE <-->|Elixir port| Bleak["Bluetooth daemons"]
    ZB <-->|Elixir port| Zigbee["Zigbee daemon"]

    Bleak <-->|BLE GATT| BTDevices["Bluetooth appliances"]
    Zigbee <--> Coordinator["Zigbee coordinator"]
    Coordinator <-->|Zigbee| ZBDevices["Zigbee appliances"]
```

[Argus.Application](lib/argus/application.ex) supervises the Phoenix endpoint, Ecto repository, PubSub, assistant, and optional device processes. At startup, each configured Bluetooth appliance gets its own worker and Python daemon. Zigbee appliances share one worker and one Python daemon. Both use newline-delimited JSON over Elixir ports.

A single PubSub instance handles three topic families. Chat uses `chat:global`, asynchronous appliance requests and state reports use `appliance:<mac>`, and synchronous appliance requests and correlated results use `appliance-sync:<mac>`. Appliance topics use lowercase MAC addresses. `SpaceLive` receives asynchronous state reports and forwards them to appliance LiveComponents, which decode the reports using `CommandPipeline`.

### How a chat request becomes a command

1. [The assistant](lib/argus/Assistant.ex) combines recent conversation history with a [directory](lib/argus/assistant/appliance_context.ex) of appliance names, spaces, and separate read and write commands. Current values come from device reads.
2. Ollama can request `read_appliance`, `control_appliance`, or `evaluate_math`. For “a little brighter,” the prompt directs the model to read the current level first, then choose an absolute percentage.
3. [The appliance tools](lib/argus/assistant/tools/control_appliance.ex) resolve the target, check the command direction and value, and call [CommandPipeline](lib/argus/device_communication/command_pipeline.ex). Dashboard controls send asynchronously. Chat waits for a matching request ID, with a default five-second device timeout.
4. Argus stores messages and ordered tool calls, including arguments and results, in PostgreSQL. Results go back to the model so it can respond or request another tool. The conversation loop allows up to ten rounds per user message.

A write can be `dispatched`, `acknowledged`, `failed`, or `timed_out`. An acknowledgment alone cannot establish the physical state. After a timeout, check the device or read its state before retrying, especially for a toggle.

### Appliance cells

An appliance can have any number of cells and standalone commands. A cell groups commands by role rather than their device-specific names. [CellTypes](lib/argus/homes/cell_types.ex) defines the required roles:

| Cell | Write roles | Read roles |
| --- | --- | --- |
| Switch | `activate`, `deactivate` | `activation_state` |
| Slider | `set_value` | `value` |

`Homes.create_appliance_cell/3` creates the cell and exactly one command for each required role in a single operation. The Steward renders one [switch](lib/argus_web/live/switch_cell_live.ex) or [slider](lib/argus_web/live/slider_cell_live.ex) component per cell, using the command names as labels and tracking its reported state independently. Appliances have no fixed control type; their cells and standalone commands determine the controls. Space icons are selected by name. Appliance icons prioritize names, then fall back to power switches, single switch or slider controls, or a generic appliance icon.

Commands attached directly to an appliance have no role. Direct reads display their reported value and a refresh button; direct writes provide a button and, when needed, a value input. Lifecycle commands do not appear as dashboard controls. The dashboard uses command IDs to address each control, while the assistant continues to resolve commands by name and direction.

### Inside the chandelier dimmer

A dimmer can combine a switch cell for power and a slider cell for brightness. Both the dashboard and assistant validate write inputs through `CommandPipeline`. Each pipeline step receives the preceding result as its first argument.

Here is the example Zigbee brightness write for endpoint 1, cluster 8, expressed as the JSON stored in PostgreSQL.

```json
[
  ["max", 0],
  ["min", 100],
  ["mul", 254],
  ["add", 50],
  ["div", 100],
  ["list", 0],
  ["prepend", [4]]
]
```

For input `50`, the first two steps clamp the percentage. Integer division gives `(50 × 254 + 50) div 100 = 127`. The final two steps produce `[4, [127, 0]]`. The daemon calls command 4 with level 127 and transition time 0. The corresponding read pipeline converts attribute 0 back to a percentage for the UI.

## Testing

Set the test database credentials in [config/test.exs](config/test.exs). The Mix test alias creates and migrates a separate test database. Physical device workers are disabled in tests.

| Command | Coverage |
| --- | --- |
| `mix test --exclude llm` | Run ExUnit without live model calls. Start here for changes to the UI, domain, tools, or command pipeline. |
| `python -m unittest discover -s test/python -v` | Check Python protocol responses and math behavior with mocked device I/O. Requires the Python dependencies. |
| `mix test --only llm` | Exercise the configured Ollama model against a simulated 100-device home. Repeated cases run ten attempts each. |
| `mix test` | Run the full ExUnit suite, including model tests. Python tests run separately. |

LLM behavior tests account for the stochastic nature of language models. Each repeated test runs ten iterations and requires at least nine to pass. A single failed iteration produces a warning without failing the overall test; two or more failures cause the test to fail. Since you're repeatedly calling a real LLM model, running tests can take some time depending on how beefy your host specs are and the model you're using.

The [model behavior suite](test/argus/assistant/llm_behavior_test.exs) currently skips the ambiguous-target case. Simulated devices test tool selection and payloads. Verify pairing and physical state changes on the actual hardware.

## Copyright and permissions

Copyright © 2025–2026 Dawson Black. All rights reserved.

Argus is a project by Dawson Black. No license is granted to copy, modify, distribute, sublicense, or commercially exploit the original portions of Argus owned by Dawson Black. **Commercial use requires prior written permission from Dawson Black.** This includes selling copies, bundling Argus into a paid product, or offering it as a paid hosted service.

This notice preserves rights granted under applicable law, GitHub’s [Terms of Service](https://docs.github.com/en/site-policy/github-terms/github-terms-of-service), and any existing licenses. Third-party components remain subject to their respective licenses. Direct permission requests to [Dawson Black](https://github.com/dawsonblack).
