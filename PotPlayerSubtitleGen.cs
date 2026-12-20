using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Text;

[assembly: AssemblyTitle("產生字幕")]
[assembly: AssemblyDescription("使用 PotPlayer Whisper 產生字幕")]
[assembly: AssemblyProduct("PotPlayer 產生字幕")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

internal static class Program
{
    private static string QuoteArg(string arg)
    {
        if (string.IsNullOrEmpty(arg))
        {
            return "\"\"";
        }

        bool needsQuotes = false;
        foreach (char c in arg)
        {
            if (c == ' ' || c == '\t' || c == '"')
            {
                needsQuotes = true;
                break;
            }
        }

        if (!needsQuotes)
        {
            return arg;
        }

        StringBuilder sb = new StringBuilder();
        sb.Append('"');
        int backslashes = 0;
        foreach (char c in arg)
        {
            if (c == '\\')
            {
                backslashes++;
            }
            else if (c == '"')
            {
                sb.Append('\\', backslashes * 2 + 1);
                sb.Append('"');
                backslashes = 0;
            }
            else
            {
                if (backslashes > 0)
                {
                    sb.Append('\\', backslashes);
                    backslashes = 0;
                }
                sb.Append(c);
            }
        }
        if (backslashes > 0)
        {
            sb.Append('\\', backslashes * 2);
        }
        sb.Append('"');
        return sb.ToString();
    }

    private static int Main(string[] args)
    {
        try
        {
            string baseDir = AppDomain.CurrentDomain.BaseDirectory;
            string scriptPath = Path.Combine(baseDir, "generate_subtitle.ps1");
            if (!File.Exists(scriptPath))
            {
                Console.Error.WriteLine("找不到腳本：" + scriptPath);
                return 1;
            }

            StringBuilder psArgs = new StringBuilder();
            psArgs.Append("-NoProfile -ExecutionPolicy Bypass -File ");
            psArgs.Append(QuoteArg(scriptPath));

            foreach (string arg in args)
            {
                psArgs.Append(' ');
                psArgs.Append(QuoteArg(arg));
            }

            ProcessStartInfo psi = new ProcessStartInfo
            {
                FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                Arguments = psArgs.ToString(),
                UseShellExecute = false
            };

            using (Process proc = Process.Start(psi))
            {
                if (proc == null)
                {
                    Console.Error.WriteLine("無法啟動 PowerShell。");
                    return 1;
                }
                proc.WaitForExit();
                return proc.ExitCode;
            }
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine("啟動失敗：" + ex.Message);
            return 1;
        }
    }
}
