var app = WebApplication.CreateBuilder(args).Build();
app.MapGet("/", () => Results.Content(
    "<!doctype html><html><title>Unlimited Parts</title>" +
    "<h1>Unlimited Parts new</h1></html>", "text/html; charset=utf-8"));
app.MapGet("/health", () => Results.Text("ok"));
app.Run();
