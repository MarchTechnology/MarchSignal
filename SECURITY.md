# Security

Do not log input answers, passwords, access tokens or full commands by default. Command preview and Git question preview are opt-in; they may expose secrets on the lock screen. Logs/session files are local and must not be committed. Treat session token records as current-user local data, not as an isolation boundary against other software running as that user.

Git retry hook never chooses yes automatically. Reject invalid or expired target records. Do not request elevation, alter system focus policy, or silently overwrite unrelated hooks. Install only reviewed source from the official repository. Report vulnerabilities privately to the repository owner; do not include credentials in public issues.
