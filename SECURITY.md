# Security Policy

## Supported versions

Only the latest release of Shotty receives security fixes.

| Version | Supported |
| ------- | --------- |
| 1.1.x   | ✅        |
| < 1.1   | ❌        |

## Reporting a vulnerability

Please **do not** open a public issue for security problems.

Report them privately through GitHub instead: open the [Security tab](https://github.com/sanyyxx/Shotty/security) of this repository and click **Report a vulnerability**.

Please include the Shotty and macOS versions, steps to reproduce, and what an attacker could do. You can expect a first reply within a few days. Once a fix is released, the report will be credited unless you prefer otherwise.

## Scope

Shotty has no network code and keeps everything on your Mac: captures go to the clipboard and to `~/Library/Application Support/Shotty/History`. Issues that are most relevant:

- access to screenshots or recordings by other apps or users;
- bypassing macOS permissions (Screen Recording, Microphone);
- code execution through crafted images or files opened in Shotty.
