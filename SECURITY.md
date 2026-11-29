# Security

vw-exec exists to keep secrets off output that gets recorded, so a way for a value to leak is the
kind of bug that matters most here. That includes a leak through vw-exec's own output, a process
argument, a file, or an error message, and a way to make it inject the wrong value.

## Reporting a vulnerability

Please don't open a public issue. Report it privately through GitHub's
[private vulnerability reporting](https://github.com/pjrobot/vw-exec/security/advisories/new),
with the command you ran and what leaked. Leave real secrets out: a throwaway item shows the
problem just as well.

You'll get a reply within a week. A fix goes into a new release, and the advisory is published
with it.

## What isn't a vulnerability

The README's [threat model](README.md#threat-model) lists what vw-exec deliberately doesn't do.
For example, it doesn't stop the command printing the value it was given, and it doesn't hide
the command's environment from other processes run by the same user.
