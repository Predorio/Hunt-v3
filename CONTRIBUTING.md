# Contributing to Hunt Toolkit V2

Thank you for your interest in contributing to Hunt Toolkit V2. Contributions should make the toolkit safer, more reliable, easier to maintain, and more useful for **authorized security testing**.

## 1. Scope and responsible use

- Work only in local labs, intentionally vulnerable environments, systems you own, or systems for which you have explicit authorization.
- Do not use project issues, pull requests, demonstrations, or test results to publish sensitive information about real targets.
- Do not contribute features intended to facilitate unauthorized access, credential theft, persistence, stealth, evasion, destructive activity, or indiscriminate exploitation.
- Keep scope validation, logging, evidence handling, and the emergency STOP mechanism reliable. Do not bypass or silently weaken these safeguards.
- Read the project's `DISCLAIMER.md` before using or contributing to the toolkit.

## 2. Ways to contribute

You can help by:

- Reporting reproducible bugs and installation problems.
- Improving documentation, setup instructions, and examples.
- Adding tests for existing functionality.
- Improving compatibility across supported Linux distributions and Termux, where practical.
- Improving error handling, input validation, logging, and safe defaults.
- Suggesting narrowly scoped features that support authorized assessments.

## 3. Before opening an issue

Please check whether a similar issue already exists. When reporting a bug, include:

- A clear title and concise description.
- The operating system, version, shell, and relevant tool versions.
- The exact command or menu option used, with secrets and sensitive target data removed.
- The expected result and the actual result.
- Relevant error messages or sanitized logs.
- Steps to reproduce the problem in a local lab or other authorized environment.

Do not include passwords, API keys, session cookies, private keys, personal data, or confidential client information. Do not attach unredacted scan output from a third-party target.

## 4. Pull request guidelines

1. Open an issue first for substantial changes so the proposed approach can be discussed.
2. Keep each pull request focused on one fix or feature.
3. Explain the problem, the change, and how you tested it.
4. Update documentation and usage examples when behavior changes.
5. Add or update tests where practical.
6. Preserve existing safety controls and make potentially disruptive behavior opt-in, clearly explained, and limited to authorized-use workflows.
7. Do not include unrelated formatting changes or generated files unless they are needed.

## 5. Code and shell-script quality

- Follow the style and conventions already used in the affected module.
- Quote shell variables, validate user-supplied input, and handle paths containing spaces safely.
- Check command availability and report missing dependencies clearly.
- Avoid exposing secrets in command output, logs, history, or reports.
- Use clear exit codes and actionable error messages.
- Make destructive or intrusive actions explicit; never run them silently.
- Keep scope checks close to the point where a target or action is selected, rather than relying only on an earlier menu check.
- Ensure the STOP mechanism can halt running work as reliably as the architecture allows.

## 6. Testing expectations

Before submitting a change:

- Run relevant tests and shell syntax checks.
- Test normal, invalid, and missing-input cases.
- Test dependency-missing and permission-error paths where practical.
- Use localhost, disposable virtual machines, intentionally vulnerable applications, or other authorized lab targets.
- Confirm that out-of-scope targets are rejected and that STOP behavior still works.
- Include the commands used for testing in the pull request description.

Never test a change against a public or third-party system without explicit authorization.

## 7. Security reports

Please do not publish exploitable vulnerabilities, credentials, private data, or detailed attack paths in a public issue. Report security-sensitive findings privately to the project maintainer using the project's designated private contact method, if one is provided. If no private reporting method is published, request one without including exploit details.

## 8. Third-party tools and licensing

Hunt Toolkit V2 integrates with or invokes third-party tools. Contributors are responsible for:

- Respecting each dependency's license and usage terms.
- Not copying third-party code or documentation without appropriate permission and attribution.
- Documenting new dependencies, installation steps, and relevant license information.
- Avoiding claims that Hunt Toolkit V2 is affiliated with or endorsed by third-party projects.

## 9. Review and acceptance

Submitting a contribution does not guarantee acceptance. Maintainers may request changes, decline contributions that weaken safety or maintainability, or adjust the implementation to fit the project's architecture.

By submitting a contribution, you confirm that you have the right to submit the work and that you have not knowingly included confidential information, credentials, or material you are not authorized to share.

Thank you for helping improve Hunt Toolkit V2 responsibly.
