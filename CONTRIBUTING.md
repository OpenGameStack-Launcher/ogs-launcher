# Contributing to Open Game Stack

First off, thank you for considering contributing to Open Game Stack (OGS)! It is contributors like you that make this tool "Standard Issue" for both indie devs and defense engineers.

## 🔰 The "Prime Directive"
**OGS is a Sovereign Tool.**
Every feature you add must adhere to one core rule: **It must work offline.**
* ❌ **Bad:** Adding a "News Feed" that crashes if the internet is down.
* ✅ **Good:** Adding a "News Feed" that gracefully hides itself when offline.
* ❌ **Bad:** Adding a dependency on a proprietary library (e.g., FMOD, Wwise) that requires a license server.
* ✅ **Good:** Integrating a new Open Source tool (e.g., Material Maker) that runs from a portable folder.

## 🛠️ Getting Started

### Prerequisites
* **Operating System:** Linux (Ubuntu 26.04 LTS or compatible) or Windows 10/11.
* **Godot 4.7.2 (Stable):** We use the standard stable release (`godot` in `PATH`). Please do not use betas or nightly builds for PRs unless specified.
* **Git:** You should be comfortable with branching, worktrees, and pull requests.

### Setup
1.  **Fork or Clone** the repository on GitHub:
    ```bash
    # Linux (Bash)
    git clone https://github.com/OpenGameStack-Launcher/ogs-launcher.git
    cd ogs-launcher
    ```
    ```powershell
    # Windows (PowerShell)
    git clone https://github.com/OpenGameStack-Launcher/ogs-launcher.git
    Set-Location ogs-launcher
    ```
2.  **Import** the `project.godot` file into the Godot 4.7.2 Editor (or run `godot --headless --editor --quit`).
3.  **Run** the project (F5 in the editor, or `godot` from the terminal) to verify the Launcher starts.

## 💻 Development & Agent Workflow

Our repository uses a structured workflow for both human contributors and autonomous AI agents. Before creating issues, implementing fixes, or reviewing Pull Requests, review our canonical workflow guides:
* **[AGENTS.md](AGENTS.md):** Overview of agent rules, skills, Dual-OS shell guidelines, and architectural invariants.
* **[Creating Issues](docs/CREATING_ISSUES.md):** Issue templates, labeling conventions, and acceptance criteria checklists.
* **[Resolving Issues](docs/RESOLVING_ISSUES.md):** Git worktree isolation, coding standards, test suite registration, and PR handoff format.
* **[Reviewing & Merging PRs](docs/REVIEWING_AND_MERGING_PRS.md):** Code review checklist, documentation stewardship, merge commit standards, and worktree cleanup.

### Quick Summary
1.  **Create an Isolated Worktree Branch:**
    ```bash
    # Linux (Bash)
    git fetch origin
    git worktree add .worktrees/issue-42 -b fix/issue-42-short-description origin/main
    cd .worktrees/issue-42
    ```
    ```powershell
    # Windows (PowerShell)
    git fetch origin
    git worktree add .worktrees/issue-42 -b fix/issue-42-short-description origin/main
    Set-Location .worktrees/issue-42
    ```
2.  **Code:** Write statically typed Godot 4.7.2 GDScript.
    * Follow the [official GDScript Style Guide](https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/gdscript_styleguide.html).
    * Use `snake_case` for variables, functions, and signals; `PascalCase` for classes and nodes; `UPPER_SNAKE_CASE` for constants.
    * Use `OgsLogger` (`const OgsLogger = preload("res://scripts/logging/logger.gd")`) for structured logging (avoid raw `print()` and never log sensitive user paths; `system_path`, `absolute_path`, and `local_path` keys are automatically redacted).
    * Keep strict LF line endings on shell scripts (`*.sh`) and avoid em-dashes or en-dashes in documentation or comments.
3.  **Test:** Ensure your changes preserve "Sovereign Mode" and pass all headless tests:
    * Add unit or scene tests in `tests/*_tests.gd` and register new suites in `tests/test_runner.gd`.
    * Run `godot --headless --editor --quit` and `godot --headless -s res://tests/test_runner.gd` (identical on Linux Bash and Windows PowerShell) and confirm `tests failed: 0`.
    * Review [docs/SECURITY_CONSIDERATIONS.md](docs/SECURITY_CONSIDERATIONS.md) for common security pitfalls.
4.  **Commit & Push:**
    * Stage all modified files including generated `.uid` files (`git status` must be clean).
    * Push your branch and open a Pull Request against `main` using `.github/pull_request_template.md`.

## 📝 Reporting Bugs & Requesting Features
Please open an Issue using the predefined templates in `.github/ISSUE_TEMPLATE/` (`bug_report.md` or `feature_request.md`) and follow [docs/CREATING_ISSUES.md](docs/CREATING_ISSUES.md).

## 📜 License
By contributing to Open Game Stack, you agree that your contributions will be licensed under its **MIT License**.
