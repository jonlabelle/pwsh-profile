#Requires -Modules Pester

<#
.SYNOPSIS
    Unit tests for Test-HttpResponse proxy support.

.DESCRIPTION
    Uses a loopback TCP fixture that acts as an HTTP proxy to verify explicit proxy
    routing, proxy authentication, direct connections, and verbose route reporting
    without relying on external endpoints.
#>

BeforeAll {
    # Suppress progress bars to prevent freezing in non-interactive environments
    $Global:ProgressPreference = 'SilentlyContinue'

    . "$PSScriptRoot/../../../Functions/NetworkAndDns/Test-HttpResponse.ps1"

    $script:ProxiedUri = 'http://proxy-target.invalid/resource'
    $script:ProxyPassword = ConvertTo-SecureString 'proxy-pass' -AsPlainText -Force
    $script:ProxyCredential = [PSCredential]::new('proxy-user', $script:ProxyPassword)
    $script:ExpectedProxyAuthorization = 'Basic ' + [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes('proxy-user:proxy-pass'))

    if (-not ('HttpResponseProxyFixture.Server' -as [Type]))
    {
        $fixtureSource = @'
using System;
using System.Collections.Generic;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;

namespace HttpResponseProxyFixture
{
    public sealed class Server : IDisposable
    {
        private readonly TcpListener listener;
        private readonly Thread thread;
        private readonly int statusCode;
        private readonly bool requireProxyAuthentication;
        private readonly List<string> requestLines = new List<string>();
        private readonly List<string> proxyAuthorizations = new List<string>();
        private volatile bool stopping;
        private Exception failure;

        public Server(int statusCode, bool requireProxyAuthentication)
        {
            this.statusCode = statusCode;
            this.requireProxyAuthentication = requireProxyAuthentication;
            listener = new TcpListener(IPAddress.Loopback, 0);
            listener.Start();
            Port = ((IPEndPoint)listener.LocalEndpoint).Port;
            thread = new Thread(Run);
            thread.IsBackground = true;
            thread.Start();
        }

        public int Port { get; private set; }

        public string Uri { get { return "http://127.0.0.1:" + Port; } }

        public string[] RequestLines
        {
            get { lock (requestLines) { return requestLines.ToArray(); } }
        }

        public string[] ProxyAuthorizations
        {
            get { lock (requestLines) { return proxyAuthorizations.ToArray(); } }
        }

        public void Dispose()
        {
            stopping = true;
            listener.Stop();
            if (!thread.Join(5000)) throw new TimeoutException("HTTP fixture did not stop.");
            if (failure != null) throw new InvalidOperationException("HTTP fixture failed.", failure);
        }

        private void Run()
        {
            while (!stopping)
            {
                TcpClient client;
                try
                {
                    client = listener.AcceptTcpClient();
                }
                catch (SocketException error)
                {
                    if (!stopping) failure = error;
                    return;
                }
                catch (InvalidOperationException error)
                {
                    if (!stopping) failure = error;
                    return;
                }

                try
                {
                    using (client)
                    using (NetworkStream stream = client.GetStream())
                    {
                        stream.ReadTimeout = 5000;
                        string[] lines = ReadHead(stream).Split(new[] { "\r\n" }, StringSplitOptions.None);
                        string authorization = null;
                        foreach (string line in lines)
                        {
                            if (line.StartsWith("Proxy-Authorization:", StringComparison.OrdinalIgnoreCase))
                            {
                                authorization = line.Substring("Proxy-Authorization:".Length).Trim();
                            }
                        }

                        lock (requestLines)
                        {
                            requestLines.Add(lines[0]);
                            if (authorization != null)
                            {
                                proxyAuthorizations.Add(authorization);
                            }
                        }

                        string response = requireProxyAuthentication && authorization == null
                            ? "HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm=\"fixture\"\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                            : "HTTP/1.1 " + statusCode + " Fixture\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                        byte[] bytes = Encoding.ASCII.GetBytes(response);
                        stream.Write(bytes, 0, bytes.Length);
                        stream.Flush();
                    }
                }
                catch (System.IO.IOException error)
                {
                    failure = error;
                    return;
                }
            }
        }

        private static string ReadHead(NetworkStream stream)
        {
            StringBuilder builder = new StringBuilder();
            int value;
            while ((value = stream.ReadByte()) != -1)
            {
                builder.Append((char)value);
                if (builder.Length >= 4 && builder.ToString(builder.Length - 4, 4) == "\r\n\r\n")
                {
                    break;
                }
            }

            return builder.ToString();
        }
    }
}
'@
        Add-Type -TypeDefinition $fixtureSource -Language CSharp
    }

    function Invoke-TestHttpResponseWithVerbose
    {
        param(
            [Parameter(Mandatory)]
            [Hashtable]$Parameters
        )

        $output = Test-HttpResponse @Parameters -Timeout 10 -Verbose 4>&1

        [PSCustomObject]@{
            Result = @($output | Where-Object { $_ -isnot [System.Management.Automation.VerboseRecord] })[0]
            VerboseMessages = @($output | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] } | ForEach-Object { $_.Message })
        }
    }
}

Describe 'Test-HttpResponse proxy support' {
    AfterEach {
        if ($script:Fixture)
        {
            $script:Fixture.Dispose()
            $script:Fixture = $null
        }
    }

    Context 'Parameter validation' {
        It 'Rejects -NoProxy combined with <Name>' -TestCases @(
            @{ Name = '-Proxy'; Parameters = @{ Proxy = 'http://127.0.0.1:8080' } }
            @{ Name = '-ProxyCredential'; Parameters = @{ ProxyCredential = [PSCredential]::new('user', (ConvertTo-SecureString 'pass' -AsPlainText -Force)) } }
            @{ Name = '-ProxyUseDefaultCredentials'; Parameters = @{ ProxyUseDefaultCredentials = $true } }
        ) {
            { Test-HttpResponse -Uri $script:ProxiedUri -NoProxy @Parameters } |
                Should -Throw '*-NoProxy cannot be used with*'
        }

        It 'Rejects -ProxyCredential combined with -ProxyUseDefaultCredentials' {
            { Test-HttpResponse -Uri $script:ProxiedUri -ProxyCredential $script:ProxyCredential -ProxyUseDefaultCredentials } |
                Should -Throw '*cannot be used together*'
        }

        It 'Rejects an empty credential instead of falling back to configured proxy credentials' {
            { Test-HttpResponse -Uri $script:ProxiedUri -ProxyCredential ([PSCredential]::Empty) } |
                Should -Throw '*must provide a usable network credential*'
        }

        It 'Rejects a proxy without a supported scheme' {
            { Test-HttpResponse -Uri $script:ProxiedUri -Proxy 'proxy.example.com:8080' } |
                Should -Throw '*Proxy must be an absolute*'
        }

        It 'Rejects credentials embedded in the proxy URI' {
            { Test-HttpResponse -Uri $script:ProxiedUri -Proxy 'http://user:secret@proxy.example.com:8080' } |
                Should -Throw '*Use -ProxyCredential instead*'
        }
    }

    Context 'Explicit proxy' {
        It 'Sends the request through the -Proxy server and reports the route' {
            $script:Fixture = [HttpResponseProxyFixture.Server]::new(202, $false)

            $invocation = Invoke-TestHttpResponseWithVerbose -Parameters @{ Uri = $script:ProxiedUri; Proxy = $script:Fixture.Uri }

            $invocation.Result.StatusCode | Should -Be 202
            $script:Fixture.RequestLines | Should -Be @("GET $script:ProxiedUri HTTP/1.1")
            $invocation.VerboseMessages | Should -Contain "Proxy route for ${script:ProxiedUri}: via explicit proxy $($script:Fixture.Uri)"
        }

        It 'Answers a proxy authentication challenge with -ProxyCredential' {
            $script:Fixture = [HttpResponseProxyFixture.Server]::new(202, $true)

            $result = Test-HttpResponse -Uri $script:ProxiedUri -Proxy $script:Fixture.Uri -ProxyCredential $script:ProxyCredential -Timeout 10

            $result.StatusCode | Should -Be 202
            $script:Fixture.ProxyAuthorizations | Should -Be @($script:ExpectedProxyAuthorization)
        }
    }

    # PowerShell 6 uses .NET Core 2.x, which lacks a settable HttpClient.DefaultProxy.
    Context 'Automatically detected proxy' -Skip:($PSVersionTable.PSVersion.Major -eq 6) {
        BeforeAll {
            $script:DefaultProxyProperty = if ($PSVersionTable.PSVersion.Major -lt 6)
            {
                [System.Net.WebRequest].GetProperty('DefaultWebProxy')
            }
            else
            {
                [System.Net.Http.HttpClient].GetProperty('DefaultProxy')
            }
        }

        BeforeEach {
            $script:OriginalDefaultProxy = $script:DefaultProxyProperty.GetValue($null)
        }

        AfterEach {
            $script:DefaultProxyProperty.SetValue($null, $script:OriginalDefaultProxy)
        }

        It 'Uses the detected proxy by default and reports the route without user info' {
            $script:Fixture = [HttpResponseProxyFixture.Server]::new(202, $false)
            $detectedProxy = [System.Net.WebProxy]::new("http://user:secret@127.0.0.1:$($script:Fixture.Port)")
            $script:DefaultProxyProperty.SetValue($null, $detectedProxy)

            $invocation = Invoke-TestHttpResponseWithVerbose -Parameters @{ Uri = $script:ProxiedUri }

            $invocation.Result.StatusCode | Should -Be 202
            $script:Fixture.RequestLines | Should -Be @("GET $script:ProxiedUri HTTP/1.1")
            $invocation.VerboseMessages | Should -Contain "Proxy route for ${script:ProxiedUri}: via system proxy http://127.0.0.1:$($script:Fixture.Port)"
            ($invocation.VerboseMessages -join "`n") | Should -Not -Match 'secret'
        }

        It 'Applies -ProxyCredential to the detected proxy' {
            $script:Fixture = [HttpResponseProxyFixture.Server]::new(202, $true)
            $script:DefaultProxyProperty.SetValue($null, [System.Net.WebProxy]::new($script:Fixture.Uri))

            $result = Test-HttpResponse -Uri $script:ProxiedUri -ProxyCredential $script:ProxyCredential -Timeout 10

            $result.StatusCode | Should -Be 202
            $script:Fixture.ProxyAuthorizations | Should -Be @($script:ExpectedProxyAuthorization)
        }

        It 'Overrides existing credentials for this invocation only and preserves per-URI bypass rules' {
            $script:Fixture = [HttpResponseProxyFixture.Server]::new(202, $true)
            $detectedProxy = [System.Net.WebProxy]::new($script:Fixture.Uri)
            $detectedProxy.BypassList = @('^http://127\.0\.0\.1:')
            $originalCredentials = [System.Net.NetworkCredential]::new('configured-user', $script:ProxyPassword)
            $detectedProxy.Credentials = $originalCredentials
            $script:DefaultProxyProperty.SetValue($null, $detectedProxy)
            $origin = [HttpResponseProxyFixture.Server]::new(200, $false)

            try
            {
                $uris = @($script:ProxiedUri, "$($origin.Uri)/bypass")
                $results = $uris | Test-HttpResponse -ProxyCredential $script:ProxyCredential -Timeout 10

                $results.StatusCode | Should -Be @(202, 200)
                $script:Fixture.ProxyAuthorizations | Should -Be @($script:ExpectedProxyAuthorization)
                $origin.RequestLines | Should -Be @('GET /bypass HTTP/1.1')
                $origin.ProxyAuthorizations | Should -BeNullOrEmpty
                [Object]::ReferenceEquals($script:DefaultProxyProperty.GetValue($null), $detectedProxy) | Should -BeTrue
                [Object]::ReferenceEquals($detectedProxy.Credentials, $originalCredentials) | Should -BeTrue
            }
            finally
            {
                $origin.Dispose()
            }
        }

        It 'Does not use stored proxy credentials when -ProxyUseDefaultCredentials is requested' {
            $script:Fixture = [HttpResponseProxyFixture.Server]::new(202, $true)
            $detectedProxy = [System.Net.WebProxy]::new($script:Fixture.Uri)
            $storedCredentials = $script:ProxyCredential.GetNetworkCredential()
            $detectedProxy.Credentials = $storedCredentials
            $script:DefaultProxyProperty.SetValue($null, $detectedProxy)

            $result = Test-HttpResponse -Uri $script:ProxiedUri -ProxyUseDefaultCredentials -Timeout 10

            # A Basic challenge cannot verify integrated authentication, but must not use the stored password.
            $result.StatusCode | Should -BeIn @(407, 202)
            $script:Fixture.ProxyAuthorizations | Should -Not -Contain $script:ExpectedProxyAuthorization
            [Object]::ReferenceEquals($detectedProxy.Credentials, $storedCredentials) | Should -BeTrue
        }

        It 'Connects directly with -NoProxy' {
            $script:Fixture = [HttpResponseProxyFixture.Server]::new(202, $false)
            $script:DefaultProxyProperty.SetValue($null, [System.Net.WebProxy]::new($script:Fixture.Uri))
            $origin = [HttpResponseProxyFixture.Server]::new(200, $false)

            try
            {
                $invocation = Invoke-TestHttpResponseWithVerbose -Parameters @{ Uri = "$($origin.Uri)/direct"; NoProxy = $true }

                $invocation.Result.StatusCode | Should -Be 200
                $origin.RequestLines | Should -Be @('GET /direct HTTP/1.1')
                $script:Fixture.RequestLines | Should -BeNullOrEmpty
                $invocation.VerboseMessages | Should -Contain "Proxy route for $($origin.Uri)/direct: direct connection (-NoProxy)"
            }
            finally
            {
                $origin.Dispose()
            }
        }
    }
}
