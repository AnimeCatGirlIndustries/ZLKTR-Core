# Venue lock proposal

Deferred. Ordinary device pairing establishes a connection, without granting
authority to pin settings or restrict a device. A future lock would need an
independent proof of authority and a recovery path if the credential is lost.
The controller lacks a reliable wall clock, so expiry alone cannot free it.

A locked setting would reject a drive override with a distinct refusal. Keep
the [configuration parser](config-file.md) independent of this proposal.
The [visit record](device-keys.md#a-venues-visit) describes display data only.

## Gaps

Define offline recovery, restart behavior and ownership transfer before
persisting any restriction. Test power loss at each write boundary.
