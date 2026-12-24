import builtins, json, os, shutil, subprocess, sys, tempfile, threading, time, unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

tmp = Path(tempfile.mkdtemp())
os.environ["HUNT_ROOT"] = str(tmp)
os.environ.pop("HUNT_STOP_FILE", None)
os.environ.pop("HUNT_SCOPE_FILE", None)
sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "ai"))
import agent, findings, llm, tools  # noqa: E402

HOST = "app.example.com"

_null = os.open(os.devnull, os.O_RDONLY)
os.dup2(_null, 0)
os.close(_null)


def write(path, text):
    (tmp / path).parent.mkdir(parents=True, exist_ok=True)
    (tmp / path).write_text(text)


def wait_for(path, timeout=6):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if path.exists():
            return True
        time.sleep(0.05)
    return path.exists()


class Tests(unittest.TestCase):
    def setUp(self):
        for child in tmp.iterdir():
            shutil.rmtree(child) if child.is_dir() else child.unlink()
        write("config/scope.txt", HOST + "\n")
        write("targets/t/recon/gf_xss.txt", f"https://{HOST}/s?q=hunter2\nhttps://evil.test/?q=1\n")
        write("runs/t/r1/dalfox/output/dalfox_results.txt",
              f"[POC][R][GET] https://{HOST}/s?q=%3Cscript%3E&token=abc123\n[POC][R] https://evil.test/?a=1\n")
        for name in ("fingerprint", "dalfox"):
            write(f"modules/{name}.sh", f'#!/bin/bash\necho "$@" >> "$HUNT_ROOT/{name}.ran"\n')

    def runner_process(self):
        write("modules/fingerprint.sh",
              '#!/bin/bash\necho started > "$HUNT_ROOT/module.started"\nsleep 2\necho done > "$HUNT_ROOT/module.done"\n')
        script = ("import sys; sys.path.insert(0, " + repr(str(Path(__file__).resolve().parent.parent / "ai")) +
                  "); import tools; print(tools.Runner('t', '" + HOST +
                  "', ask=lambda _: 'APPROVE').run('fingerprint'), flush=True)")
        return subprocess.Popen([sys.executable, "-c", script], env=os.environ.copy(),
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)

    def test_findings_are_scoped_and_redacted(self):
        found = findings.collect("t", HOST)
        text = json.dumps(found)
        self.assertEqual(sorted(f["tool"] for f in found.values()), ["dalfox", "recon"])
        for secret in ("hunter2", "abc123", "script", "evil.test"):
            self.assertNotIn(secret, text)

    def test_redact(self):
        self.assertNotIn("s3cr3t", findings.redact("Cookie: sid=s3cr3t"))
        self.assertNotIn("s3cr3t", findings.redact("password=s3cr3t"))

    def test_every_tool_run_requires_fresh_approval(self):
        answers = iter(["APPROVE", "no"])
        prompts = []
        runner = tools.Runner("t", HOST, ask=lambda prompt: (prompts.append(prompt), next(answers))[1])
        self.assertIn("status 0", runner.run("fingerprint"))
        self.assertIn("declined", runner.run("fingerprint"))
        self.assertEqual(len(prompts), 2)
        self.assertTrue(all("APPROVE" in prompt for prompt in prompts))
        self.assertEqual(len((tmp / "fingerprint.ran").read_text().splitlines()), 1)

    def test_active_tool_also_requires_approval(self):
        runner = tools.Runner("t", HOST, ask=lambda _: "no")
        self.assertIn("declined", runner.run("dalfox"))
        self.assertFalse((tmp / "dalfox.ran").exists())

    def test_unknown_and_out_of_scope_tools_are_refused(self):
        runner = tools.Runner("t", HOST, ask=lambda _: "APPROVE")
        self.assertIn("Refused", runner.run("sqlmap"))
        self.assertIn("Refused", tools.Runner("t", "evil.test").run("fingerprint"))

    def test_stop_refuses_without_prompt_or_execution(self):
        prompts = []
        runner = tools.Runner("t", HOST, ask=lambda prompt: (prompts.append(prompt), "APPROVE")[1])
        write("STOP", "")
        self.assertIn("STOP", runner.run("fingerprint"))
        self.assertEqual(prompts, [])
        self.assertFalse((tmp / "fingerprint.ran").exists())

    def test_approved_run_gets_filtered_urls(self):
        write("modules/dalfox.sh", '#!/bin/bash\ncat "$2" > "$HUNT_ROOT/seen"\n')
        tools.Runner("t", HOST, ask=lambda _: "APPROVE").run("dalfox")
        self.assertNotIn("evil.test", (tmp / "seen").read_text())

    def test_lock_is_taken_before_approval_prompt(self):
        nested_prompts = []
        nested_results = []

        def ask(_):
            nested_results.append(tools.Runner(
                "t", HOST,
                ask=lambda prompt: (nested_prompts.append(prompt), "APPROVE")[1]
            ).run("fingerprint"))
            return "no"

        result = tools.Runner("t", HOST, ask=ask).run("fingerprint")
        self.assertIn("declined", result)
        self.assertEqual(len(nested_results), 1)
        self.assertIn("already holds", nested_results[0])
        self.assertEqual(nested_prompts, [])

    def test_second_run_is_refused_without_prompt(self):
        first = self.runner_process()
        try:
            self.assertTrue(wait_for(tmp / "module.started"), "first module did not start")
            prompts = []
            result = tools.Runner("t", HOST, ask=lambda prompt: (prompts.append(prompt), "APPROVE")[1]).run("fingerprint")
            self.assertIn("already holds", result)
            self.assertEqual(prompts, [])
            self.assertTrue((tmp / "private/ai/locks/t.lock").is_file())
        finally:
            first.wait(timeout=8)
            first.stdout.close()
            first.stderr.close()

    def test_lock_released_after_refusal_and_module_failure(self):
        prompts = []
        runner = tools.Runner("t", HOST, ask=lambda prompt: (prompts.append(prompt), "no")[1])
        self.assertIn("declined", runner.run("fingerprint"))
        write("modules/fingerprint.sh", "#!/bin/bash\nexit 7\n")
        runner.ask = lambda prompt: (prompts.append(prompt), "APPROVE")[1]
        self.assertIn("status 7", runner.run("fingerprint"))
        write("modules/fingerprint.sh", '#!/bin/bash\necho ok > "$HUNT_ROOT/retried"\n')
        self.assertIn("status 0", runner.run("fingerprint"))
        self.assertEqual(len(prompts), 3)
        self.assertTrue((tmp / "retried").is_file())
        self.assertTrue((tmp / "private/ai/locks/t.lock").is_file())

    def test_killed_agent_keeps_lock_until_live_module_exits(self):
        first = self.runner_process()
        try:
            self.assertTrue(wait_for(tmp / "module.started"), "module did not start")
            first.kill()
            first.wait(timeout=3)
            prompts = []
            result = tools.Runner("t", HOST, ask=lambda prompt: (prompts.append(prompt), "APPROVE")[1]).run("fingerprint")
            self.assertIn("already holds", result)
            self.assertEqual(prompts, [])
            self.assertTrue(wait_for(tmp / "module.done", timeout=6), "orphaned module did not finish")
            deadline = time.monotonic() + 5
            result = "Refused: another HUNT AI run still holds the workspace lock."
            while time.monotonic() < deadline:
                prompts.clear()
                result = tools.Runner("t", HOST, ask=lambda prompt: (prompts.append(prompt), "no")[1]).run("fingerprint")
                if "declined" in result:
                    break
                time.sleep(0.05)
            self.assertIn("declined", result)
            self.assertEqual(len(prompts), 1)
        finally:
            if first.poll() is None:
                first.kill()
                first.wait(timeout=3)
            first.stdout.close()
            first.stderr.close()

    def test_lock_file_symlink_is_rejected(self):
        lock_dir = tmp / "private/ai/locks"
        lock_dir.mkdir(parents=True)
        outside = tmp / "outside.lock"
        outside.write_text("")
        (lock_dir / "t.lock").symlink_to(outside)
        prompts = []
        result = tools.Runner("t", HOST, ask=lambda prompt: (prompts.append(prompt), "APPROVE")[1]).run("fingerprint")
        self.assertIn("Refused", result)
        self.assertEqual(prompts, [])
        self.assertEqual(outside.read_text(), "")

    def test_agent_loop_over_http(self):
        replies = [{"role": "assistant", "content": None, "tool_calls": [
            {"id": "1", "type": "function", "function": {"name": "run_fingerprint", "arguments": "{}"}}]},
            {"role": "assistant", "content": "Done."}]
        seen = []

        class Fake(BaseHTTPRequestHandler):
            def do_POST(self):
                seen.append(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
                body = json.dumps({"choices": [{"message": replies.pop(0)}]}).encode()
                self.send_response(200)
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *a):
                pass

        server = HTTPServer(("127.0.0.1", 0), Fake)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        llm.PROVIDERS["local"]["base_url"] = f"http://127.0.0.1:{server.server_port}/v1"
        bot = agent.Agent(llm.LLM("local", "m", ""), tools.Runner("t", HOST, ask=lambda _: "APPROVE"), "agent")
        self.assertEqual(bot.ask("check it"), "Done.")
        server.shutdown()
        server.server_close()
        self.assertTrue((tmp / "fingerprint.ran").exists())
        self.assertEqual(seen[1]["messages"][-1]["role"], "tool")
        self.assertNotIn("hunter2", json.dumps(seen))

    def test_ask_mode_cannot_run(self):
        bot = agent.Agent(None, tools.Runner("t", HOST), "ask")
        self.assertIn("Refused", bot.call_tool("run_fingerprint", "{}"))
        self.assertNotIn("run_", json.dumps(agent.tool_specs("ask")))


if __name__ == "__main__":
    unittest.main()
