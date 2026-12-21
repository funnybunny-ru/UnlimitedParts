var app = WebApplication.CreateBuilder(args).Build();
app.MapGet("/", () => Results.Content(
    "<!doctype html><html><title>Unlimited Parts</title>" +
    "<h2>Unlimited Parts new</h2></html>", "text/html; charset=utf-8"));
app.MapGet("/health", () => Results.Text("ok"));
app.Run();
