# Argus

Argus is a local smart home platform built by [Dawson Black](https://github.com/dawsonblack). Control Bluetooth and Zigbee devices from a Phoenix LiveView dashboard or ask a local language model to operate them through the same Elixir command pipeline.

**Milestone · 0.2.0** · [Run locally](#run-locally) · [Architecture](#architecture) · [Testing](#testing) · [Rights](#copyright-and-permissions)

> “Dim the living room chandelier to 50%.”

With the example chandelier configured, Argus can look up its `brightness` command, translate 50% into Zigbee level 127, and send the request to the coordinator. The dashboard tracks what you **requested** separately from what the light **reported**. That distinction matters when a device is slow, offline, or changed at the wall.

## What you can do

| View | Purpose |
| --- | --- |
| `/homes` | View, create, and enter homes. |
| `/homes/:slug` | Manage a home, create spaces, and navigate between them. |
| `/homes/:home_slug/:space_slug` | Manage a space, add appliances (not fully configured), and control connected devices while monitoring their reported state. |
| `/chat` | Interact with the LLM-powered Argus assistant and explore conversation history, make requests, and view their results. |

The [router](lib/argus_web/router.ex) also exposes read-only JSON routes under `/api/homes` for retrieving stored home, space, appliance, and command information.

**Current limits.** The dashboard supports multiple homes. Chat uses a shared conversation and targets the home with slug `house`. Each appliance tool call addresses one appliance. Model choices can vary, especially when several devices have similar names. Include the space in a request.

## Run locally

These instructions are for the owner and authorized developers. Start with a fresh development database and the radios disabled. This lets you explore the interface without Python, Ollama, or physical devices.

### 1. Configure Phoenix and PostgreSQL

Install Git, Elixir with Mix and a compatible Erlang/OTP release, and PostgreSQL. [Mix](mix.exs) declares Elixir `~> 1.14`. Run commands from the repository root.

In [config/dev.exs](config/dev.exs), set the `Argus.Repo` credentials for a local role that can create `argus_dev`, or create that database in advance. Replace the machine-specific `http:` option **inside the existing endpoint configuration** with this line.

```elixir
http: [ip: {127, 0, 0, 1}, port: 4000],
```

Add this separate setting at the top level of the same file.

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

Open [the homes page](http://127.0.0.1:4000/homes). Create a home named **House** with a placeholder address, add a space named **Living Room**, then refresh. The space should still appear. With workers disabled, device requests have no radio connection and can time out.

> [!CAUTION]
> Skip `mix setup` on this revision. Its `ecto.setup` alias expects `priv/repo/seeds.exs`, which is absent. The two available scripts are destructive. [home_seeds.exs](priv/repo/home_seeds.exs) truncates homes, spaces, appliances, and commands. [message_seeds.exs](priv/repo/message_seeds.exs) clears chat history and associated tool calls.

### 3. Enable optional services

**Local chat.** Start Ollama and run `ollama pull qwen3:8b`. Argus calls `http://localhost:11434/api/chat` with an 8,192-token context window. Change the model, port, or context size in [config/config.exs](config/config.exs). For a first check, open [chat](http://127.0.0.1:4000/chat) and ask which appliances are available. An empty home has an empty directory.

**Math and radio adapters.** Create a virtual environment with `python -m venv .venv`. Activate it in the shell that starts Phoenix, then run `python -m pip install -r requirements.txt`. The workers and math tool invoke `python` by name. The [math script](assets/scripts/evaluate_latex.py) uses SymPy and can run with device workers disabled.

**Hardware.** Stop Phoenix before pairing. Configure the relevant device records and commands, remove the `:start_device_workers, false` override, then restart Phoenix. This switch starts both the Bluetooth supervisor and the Zigbee worker.

- **Zigbee** uses an EZSP coordinator. Set the serial path in [zigbee_daemon.py](assets/scripts/zigbee_daemon.py). For example, run `python assets/scripts/pair_zigbee.py --port COM3 --seconds 120` and put the device in pairing mode. Substitute the same port in both places. Pairing updates `zigbee.db`. Configure the appliance and its endpoint, cluster, and commands separately in PostgreSQL.
- **Bluetooth LE** uses Bleak. Configure the device identifier for the host platform, the characteristic UUIDs, and any required lifecycle handshake. The noise maker in the home seed script illustrates how separate read and write commands share a property name.

Use [Argus.Homes](lib/argus/homes.ex) to create an appliance under a home or space and add its commands. Read the home seed script for examples before adapting individual definitions. Device addresses and command mappings are specific to the hardware.

## Architecture

Argus has two entry points for controlling devices. The web interface sends commands through LiveView, while the assistant uses tools selected by its language model. Both paths use the same command pipeline.

### Where to start

| To understand | Start with |
| --- | --- |
| Application startup and supervision | [Argus.Application](lib/argus/application.ex) |
| Assistant behavior and the conversation loop | [Argus.Assistant](lib/argus/Assistant.ex) |
| Ollama integration and tool execution | [LLM](lib/argus/assistant/llm.ex) and [Tools](lib/argus/assistant/tools.ex) |
| Direct appliance controls | [SpaceLive](lib/argus_web/live/space_live.ex) and [ApplianceControls](lib/argus_web/live/appliance_controls.ex) |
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

### Inside the chandelier dimmer

An appliance record specifies its protocol and UI type (`switch` or `switch_slider`). Its command records define `read`, `write`, or `lifecycle` operations. Each pipeline step receives the preceding result as its first argument.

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
