# Raxol Documentation

Raxol is a multi-surface application runtime for Elixir. One TEA module renders to terminal, browser, SSH, and MCP.

For the extracted, ready-to-run agent stack built on this framework, including
the agent runtime, payments, broker, and CLI, see
[raxol-agent](https://github.com/DROOdotFOO/raxol-agent).

## Start here

- [Quickstart](getting-started/QUICKSTART.md): build a terminal app
- [Build Your First Agent](https://github.com/DROOdotFOO/raxol-agent/blob/main/docs/getting-started/BUILD_AN_AGENT.md): add tools and skills
- [Core Concepts](getting-started/CORE_CONCEPTS.md): understand TEA, Components, and the runtime
- [Component Gallery](getting-started/COMPONENT_GALLERY.md): browse Components and examples

## Cookbook

- [Building Apps](cookbook/BUILDING_APPS.md): TEA patterns, state machines, scrollable lists
- [SSH Deployment](cookbook/SSH_DEPLOYMENT.md): serve apps over SSH, Fly.io
- [Theming](cookbook/THEMING.md): colors, theme system, accessibility
- [LiveView Integration](cookbook/LIVEVIEW_INTEGRATION.md): embed terminals in Phoenix
- [Performance](cookbook/PERFORMANCE_OPTIMIZATION.md): 60fps rendering, diffing, caching

## Product areas

- [Components](getting-started/COMPONENT_GALLERY.md): browse the component catalog and demos
- [Surfaces](guides/SURFACES.md): render one TEA app to terminal, LiveView, SSH, and MCP
- [Agents](https://github.com/DROOdotFOO/raxol-agent/blob/main/docs/features/AGENT_FRAMEWORK.md): TEA agents, backends, tools, and teams
- [Payments](https://github.com/DROOdotFOO/raxol-agent/blob/main/docs/features/AGENTIC_COMMERCE.md): wallets, spend gates, HTTP 402, Xochi, and settlement receipts
- [$RAXOL token facts](https://raxol.io/token): contract addresses and pair link

## Features

See the [feature catalog](features/README.md) for agents, MCP, commerce,
distributed systems, developer tools, and alternate surfaces.

## Design

- [Why OTP](WHY_OTP.md): why the BEAM changes what a UI runtime can do
- [Why Raxol](WHY_RAXOL.md): comparison with Python agent stacks
- [Philosophy](PHILOSOPHY.md): the projection law behind rendering decisions

## Reference

- [Architecture](core/ARCHITECTURE.md)
- [Harness Architecture](https://github.com/DROOdotFOO/raxol-agent/blob/main/docs/harness/architecture.md): the agent-session engine, its contract and journal
- [Buffer API](core/BUFFER_API.md)
- [Tool/Action Catalog](https://github.com/DROOdotFOO/raxol-agent/blob/main/docs/reference/TOOL_CATALOG.md): every LLM-callable tool, generated
- [Architecture Decisions](adr/)
- [Ubiquitous Language](UBIQUITOUS_LANGUAGE.md): the domain glossary
- [Plugin Development](plugins/)
- [Benchmarks](bench/README.md)
- [Development](development/README.md): setup, commands, troubleshooting
- [Testing](testing/README.md): running tests, helpers, property-based testing
- [Configuration](cookbook/CONFIG.md): TOML config, environment overrides

## Examples

- [Examples Learning Path](../examples/README.md): runnable examples, beginner to advanced
- `mix raxol.playground`: interactive Component catalog with 42 demos

## Documentation ownership

| Content | Canonical home |
| --- | --- |
| User tasks and concepts | `getting-started/`, `cookbook/`, `guides/` |
| Capability details | `features/` |
| Stable internals and API contracts | `core/`, `harness/` |
| Accepted design decisions | `adr/` |
| Current work | [`ROADMAP.md`](../ROADMAP.md) |

Keep proposals only while a decision is in flight. Once code, an ADR, or a
canonical guide absorbs the decision, Git history is the archive.

## Project

- [API Docs](https://hexdocs.pm/raxol)
- [GitHub](https://github.com/DROOdotFOO/raxol)
- [Roadmap](../ROADMAP.md)
- [Issues](https://github.com/DROOdotFOO/raxol/issues)
