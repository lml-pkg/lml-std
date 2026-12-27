// Test-only P/Invoke harness for the same bitcode linked into test_std.
using System;
using System.IO;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

public static class WinHttpLoopback
{
    const string Lib = "lml-winhttp-test.dll";
    [StructLayout(LayoutKind.Sequential)]
    struct Buffer { public IntPtr Data; public int Length, Capacity; }
    [DllImport(Lib)] static extern void lml_http_session_init(IntPtr session);
    [DllImport(Lib)] static extern void lml_http_session_close(IntPtr session);
    [DllImport(Lib)] static extern void lml_buf_init(ref Buffer buf);
    [DllImport(Lib)] static extern void lml_buf_free(ref Buffer buf);
    [DllImport(Lib, ExactSpelling = true, CharSet = CharSet.Unicode)]
    static extern int lml_http_request_w(IntPtr session, string agent, string method,
        string host, ushort port, int secure, string target, string headers, byte[] body,
        int size, int timeout, ref Buffer buf, out int status, out int error);

    static readonly byte[] Json = Encoding.UTF8.GetBytes("{\"text\":\"\u2603\"}");
    const string Target = "/echo?q=%E2%98%83";

    static void Check(bool ok, string message)
    {
        if (!ok) throw new InvalidOperationException(message);
    }

    static void Serve(TcpListener server, X509Certificate2 cert, string test, IntPtr session,
        ManualResetEventSlim clientFinished)
    {
        using var client = server.AcceptTcpClient();
        client.ReceiveTimeout = client.SendTimeout = 8000;
        using var tls = new SslStream(client.GetStream());
        if (test == "untrusted") {
            try { tls.AuthenticateAsServer(cert); }
            catch (System.Security.Authentication.AuthenticationException) { }
            catch (IOException) { }
            return; // The client must independently report a certificate error.
        }
        tls.AuthenticateAsServer(cert);
        using var reader = new StreamReader(tls, Encoding.UTF8, false);
        Check(reader.ReadLine() == "POST " + Target + " HTTP/1.1", "request target");
        var headers = new System.Collections.Generic.Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
        for (string line; (line = reader.ReadLine()) != "";) {
            int sep = line.IndexOf(':');
            headers[line.Substring(0, sep)] = line.Substring(sep + 1).Trim();
        }
        Check(headers["Content-Type"] == "application/json" && headers["X-Test"] == "local", "headers");
        Check(headers["Content-Length"] == Json.Length.ToString(), "JSON byte length");
        var text = new char[Encoding.UTF8.GetCharCount(Json)];
        Check(reader.ReadBlock(text, 0, text.Length) == text.Length &&
            new string(text) == Encoding.UTF8.GetString(Json), "JSON content");

        // Close after the request has arrived but before replying. This is not cancellation.
        if (test == "close") lml_http_session_close(session);
        string status = test == "http-error" ? "422 Unprocessable Entity" : "200 OK";
        bool stall = test == "timeout";
        int length = stall ? 8192 : Json.Length;
        var head = Encoding.ASCII.GetBytes($"HTTP/1.1 {status}\r\nConnection: close\r\nContent-Length: {length}\r\n\r\n");
        tls.Write(head, 0, head.Length);
        if (stall) {
            tls.Write(new byte[4096], 0, 4096);
            tls.Flush();
            // WinHTTP's timer can fire several seconds late. Do not convert a stall
            // into an orderly EOF: some versions accept a short body on close.
            Check(clientFinished.Wait(TimeSpan.FromSeconds(40)), "no receive timeout");
        } else tls.Write(Json, 0, Json.Length);
    }

    public static void Run(X509Certificate2 trusted, X509Certificate2 untrusted)
    {
        IntPtr session = Marshal.AllocHGlobal(8);
        Buffer buf = default;
        lml_http_session_init(session);
        lml_buf_init(ref buf);
        try {
            foreach (var test in new[] { "echo", "invalid", "untrusted", "timeout", "close", "http-error" }) {
                using var server = new TcpListener(IPAddress.Loopback, 0);
                server.Start();
                ushort port = (ushort)((IPEndPoint)server.LocalEndpoint).Port;
                var cert = test == "untrusted" ? untrusted : trusted;
                using var finished = new ManualResetEventSlim();
                var task = test == "invalid" ? Task.CompletedTask :
                    Task.Run(() => Serve(server, cert, test, session, finished));
                int saved = buf.Length;
                int ok = lml_http_request_w(session, null, "POST", "127.0.0.1", port, 1,
                    test == "invalid" ? "bad" : Target, "Content-Type: application/json\r\nX-Test: local",
                    Json, Json.Length, test == "timeout" ? 500 : 5000, ref buf, out int status, out int error);
                finished.Set();
                server.Stop();
                task.GetAwaiter().GetResult();
                Console.WriteLine($"WinHTTP {test}: ok={ok} status={status} error={error} length={buf.Length}");
                int expected = test == "invalid" ? 87 : test == "untrusted" ? 12175 : test == "timeout" ? 12002 : 0;
                Check(error == expected && ok == (expected == 0 ? 1 : 0), test + " transport");
                Check(status == (ok == 0 ? 0 : test == "http-error" ? 422 : 200), test + " status");
                Check(buf.Length == saved + ok * Json.Length && Marshal.ReadByte(buf.Data, buf.Length) == 0, test + " length");
                for (int i = 0; i < buf.Length; i++)
                    Check(Marshal.ReadByte(buf.Data, i) == Json[i % Json.Length], test + " body");
            }
        } finally {
            lml_buf_free(ref buf);
            lml_http_session_close(session);
            Marshal.FreeHGlobal(session);
        }
    }
}
