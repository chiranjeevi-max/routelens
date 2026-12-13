# Security Policy

## Supported versions

Security fixes are applied to the latest published release and the current `main` branch. RouteLens does not maintain long-term support branches.

## Reporting a vulnerability

Please use GitHub's private vulnerability reporting:

1. Open the repository's **Security** tab.
2. Choose **Report a vulnerability**.
3. Include the app version or commit, macOS version, reproduction steps, impact, and any suggested fix.

Do not open a public issue for a suspected vulnerability. If private reporting is unavailable, open a minimal public issue asking for a private channel and leave out exploit details.

This is a volunteer project. Reports are acknowledged on a best-effort basis, normally within five business days. There is no guaranteed response or fix deadline.

## Scope

RouteLens parses kernel-provided buffers and reads local process metadata. Crashes, out-of-bounds reads, parsing errors, or logic flaws in those paths are in scope, especially when they cross a privilege boundary.

The app is intentionally unsandboxed and can be run as root to inspect other users' sockets. Issues that require an already-compromised privileged account, or that only demonstrate the documented consequences of running an unsandboxed inspection tool as root, are generally out of scope.

RouteLens makes no network requests and collects no telemetry. Reports about data leaving the machine should be treated as security issues.

## Safe harbor

Good-faith research that follows this policy will not be pursued legally. Do not access data you do not own, degrade other users' systems, or publish exploit details before a fix is available.
