# Reviewing the data model

Use these failure cases when changing shared data or ownership.

| Risk | Check |
|---|---|
| A reader spins on a writer it has preempted | Pause the writer during publication. The reader must return a complete value within its bound. See [real-time rules](spec/realtime.md). |
| Two fields encode incompatible states | Use one tagged union and exhaustively switch on its cases. Test refusal and reset transitions. |
| A borrowed buffer outlives the publication that owns it | State the valid interval and test reuse of the backing storage. |
| A hot loop scans cold metadata | Keep operational fields compact. Measure target layout and cache behavior before changing alignment or widths. |
| Different callers implement different conversions | Put shared conversions in the model and pin boundary values with independent vectors. |
| A transition performs device I/O | Return the requested effect to the consumer. Verify a failed effect cannot commit an unobserved transition. |

[Design](design.md) defines the module boundary. [Open issues](open.md) covers unresolved representation choices.
