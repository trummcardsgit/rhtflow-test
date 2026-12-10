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
    def test_lan_private_and_explicit(self):
        bind, nets = c.lan_config("192.168.20.5", ["192.168.20.0/24","10.7.0.0/24"])
        self.assertEqual(bind,"192.168.20.5")
        self.assertEqual(len(nets),2)
        for ip, allow in [("0.0.0.0",["192.168.20.0/24"]),("8.8.8.8",["10.0.0.0/8"]),("127.0.0.1",["10.0.0.0/8"]),("192.168.20.5",[]),("192.168.20.5",["0.0.0.0/0"]),("192.168.20.5",["8.8.8.0/24"])]:
            with self.assertRaises(ValueError): c.lan_config(ip,allow)
    def test_auth_and_allowlist(self):
        import ipaddress
        from types import SimpleNamespace
        server=SimpleNamespace(expected_host=c.COMPANY_HOST,tokens=("one-code","second-code"),networks=(ipaddress.ip_network("192.168.20.0/24"),))
        self.assertTrue(c.FlowiServer.verify_request(server,None,("192.168.20.7",123)))
        self.assertFalse(c.FlowiServer.verify_request(server,None,("192.168.21.7",123)))
        handler=object.__new__(c.Handler)
        handler.server=server
        handler.headers={"Host":c.COMPANY_HOST,"Origin":c.ORIGIN,"Authorization":"Bearer second-code"}
        self.assertTrue(handler.authenticated())
        handler.headers["Authorization"]="Bearer wrong"
        self.assertFalse(handler.authenticated())
        handler.headers["Authorization"]="Bearer one-code"
        handler.headers["Origin"]="https://example.com"
        self.assertFalse(handler.authenticated())
        handler.headers["Origin"]=c.ORIGIN
        handler.headers["Host"]="example.com"
        self.assertFalse(handler.authenticated())
if __name__=="__main__": unittest.main()
