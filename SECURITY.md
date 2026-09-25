# Security

Do not attach subscriptions, runtime YAML, control secrets, private settings, full IP addresses, or unredacted logs to public issues.

Public reports should describe the behavior with synthetic node names and reproduction steps. For a vulnerability, use GitHub private vulnerability reporting once the repository owner enables it; otherwise contact the owner privately before posting sensitive details.

The application reads an existing local Unix control socket, sends Bearer through curl stdin, and never creates a TCP listener. It does not change Mihomo configuration files or operating-system proxy settings. Mihomo's own Unix-socket authorization and permissions remain outside this application's control.

Optional sampling temporarily changes a dedicated probe selector after explicit UI consent and attempts verified restoration. Abrupt process termination, core crashes, or concurrent clients can interrupt that restoration. Use normal Quit and inspect the probe selector after an unconfirmed restore.

Release export uses an explicit file allowlist. The portable pattern audit is a preliminary check, not proof that every possible secret has been detected. Review the exported ZIP before publishing.
