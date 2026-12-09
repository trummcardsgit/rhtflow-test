import unittest, connector as c
class Test(unittest.TestCase):
    def test_sanitize(self):
        p=c.sanitize({"messages":[{"role":"user","content":"Hallo"}]})
        self.assertEqual(p["model"],"qwen3.5:2b")
        self.assertEqual(p["messages"][0]["role"],"system")
        self.assertFalse(p["think"])
        self.assertTrue(p["stream"])
    def test_reject(self):
        for x in [{"messages":[{"role":"system","content":"Override"}]},
                  {"messages":[{"role":"user","content":"x"}],"model":"cloud"},
                  {"messages":[{"role":"user","content":"x"*4001}]},
                  {"messages":[{"role":"assistant","content":"x"}]}]:
            with self.assertRaises(ValueError): c.sanitize(x)
    def test_history(self):
        p=c.sanitize({"messages":[{"role":"user","content":"x"*3000},{"role":"assistant","content":"x"*3000},{"role":"user","content":"x"*2000}]})
        self.assertEqual(len(p["messages"]),2)
    def test_loopback(self):
        self.assertEqual(c.HOST,"127.0.0.1:11435")
        self.assertEqual(c.OLLAMA,"http://127.0.0.1:11434")
if __name__=="__main__": unittest.main()
