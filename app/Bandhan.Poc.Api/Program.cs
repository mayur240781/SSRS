using System.Diagnostics;
using Azure.Identity;
using Azure.Messaging.ServiceBus;
using Azure.Monitor.OpenTelemetry.AspNetCore;
using Bandhan.Poc.Api;
using Npgsql;

var builder = WebApplication.CreateBuilder(args);
builder.Logging.AddJsonConsole(options => options.IncludeScopes = true);

var credential = new DefaultAzureCredential();
if (!string.IsNullOrWhiteSpace(builder.Configuration["APPLICATIONINSIGHTS_CONNECTION_STRING"]))
{
    // The Application Insights resource rejects key-only ingestion, so telemetry is sent with the workload identity.
    builder.Services.AddOpenTelemetry().UseAzureMonitor(options => options.Credential = credential);
}

var serviceBusNamespace = builder.Configuration["SERVICEBUS_NAMESPACE"];
var serviceBusQueue = builder.Configuration["SERVICEBUS_QUEUE"] ?? "customer-events";
ServiceBusSender? sender = null;
if (!string.IsNullOrWhiteSpace(serviceBusNamespace))
{
    var serviceBusClient = new ServiceBusClient(serviceBusNamespace, credential);
    builder.Services.AddSingleton(serviceBusClient);
    sender = serviceBusClient.CreateSender(serviceBusQueue);

    if (builder.Configuration["APP_MODE"] == "consumer")
    {
        builder.Services.AddSingleton(serviceBusClient.CreateProcessor(serviceBusQueue));
        builder.Services.AddHostedService<CustomerEventConsumer>();
    }
}

var connectionString = builder.Configuration.GetConnectionString("Postgres");
NpgsqlDataSource? dataSource = string.IsNullOrWhiteSpace(connectionString)
    ? null
    : NpgsqlDataSource.Create(connectionString);

if (dataSource is not null)
{
    builder.Services.AddSingleton(dataSource);
}

var app = builder.Build();

if (dataSource is not null)
{
    await EnsureSchemaAsync(dataSource, app.Lifetime.ApplicationStopping);
}

app.Use(async (context, next) =>
{
    context.Response.Headers["X-Correlation-ID"] = Activity.Current?.TraceId.ToString() ?? context.TraceIdentifier;
    await next();
});

app.UseDefaultFiles();
app.UseStaticFiles();

app.MapGet("/health/live", () => Results.Ok(new { status = "ok" }));

app.MapGet("/health", async () =>
{
    if (dataSource is null)
    {
        return Results.Json(new { status = "degraded", database = "down" }, statusCode: StatusCodes.Status503ServiceUnavailable);
    }

    try
    {
        await using var connection = await dataSource.OpenConnectionAsync();
        await using var command = new NpgsqlCommand("SELECT 1", connection);
        await command.ExecuteScalarAsync();
        return Results.Ok(new { status = "ok", database = "up" });
    }
    catch (Exception)
    {
        return Results.Json(new { status = "degraded", database = "down" }, statusCode: StatusCodes.Status503ServiceUnavailable);
    }
});

app.MapGet("/api/info", (IConfiguration configuration) => Results.Ok(new
{
    name = "Bandhan QACoE",
    environment = configuration["APP_ENVIRONMENT"] ?? "local",
    resourceGroup = configuration["APP_RESOURCE_GROUP"] ?? "local",
    version = configuration["APP_VERSION"] ?? "local"
}));

app.MapGet("/api/notes", async () =>
{
    if (dataSource is null)
    {
        return Results.Json(Array.Empty<NoteRow>());
    }

    await using var connection = await dataSource.OpenConnectionAsync();
    await using var command = new NpgsqlCommand(
        "SELECT id, body, created_at FROM notes ORDER BY id DESC LIMIT 50",
        connection);
    await using var reader = await command.ExecuteReaderAsync();
    var notes = new List<NoteRow>();
    while (await reader.ReadAsync())
    {
        notes.Add(new NoteRow(
            reader.GetInt32(0),
            reader.GetString(1),
            reader.GetFieldValue<DateTime>(2).ToUniversalTime().ToString("o")));
    }

    return Results.Ok(notes);
});

app.MapPost("/api/notes", async (NoteRequest request) =>
{
    var text = request.Text?.Trim() ?? "";
    if (text.Length is 0 or > 200)
    {
        return Results.BadRequest(new { error = "A note must be between 1 and 200 characters." });
    }

    if (dataSource is null)
    {
        return Results.Json(new { error = "Database is not configured." }, statusCode: StatusCodes.Status503ServiceUnavailable);
    }

    await using var connection = await dataSource.OpenConnectionAsync();
    await using var command = new NpgsqlCommand(
        "INSERT INTO notes (body) VALUES ($1) RETURNING id, body, created_at",
        connection);
    command.Parameters.AddWithValue(text);
    await using var reader = await command.ExecuteReaderAsync();
    await reader.ReadAsync();
    var note = new NoteRow(
        reader.GetInt32(0),
        reader.GetString(1),
        reader.GetFieldValue<DateTime>(2).ToUniversalTime().ToString("o"));
    return Results.Created($"/api/notes/{note.Id}", note);
});

app.MapGet("/api/test/log", (ILogger<Program> logger) =>
{
    logger.LogInformation("Observability test log written for {Scenario}", "OBS-001");
    return Results.Ok(new { traceId = Activity.Current?.TraceId.ToString() });
});

app.MapGet("/api/test/error", (ILogger<Program> logger) =>
{
    // Logged rather than thrown: an unhandled exception would clear the X-Correlation-ID header.
    // Azure Monitor records the logged exception in AppExceptions under the request's operation ID.
    var exception = new InvalidOperationException("Simulated failure for observability testing.");
    logger.LogError(exception, "Observability test error raised for {Scenario}", "OBS-002");
    return Results.Problem(exception.Message, statusCode: StatusCodes.Status500InternalServerError);
});

app.MapGet("/api/test/slow", async (int? ms) =>
{
    var delay = Math.Clamp(ms ?? 3000, 0, 10000);
    await Task.Delay(delay);
    return Results.Ok(new { delayMs = delay, traceId = Activity.Current?.TraceId.ToString() });
});

app.MapPost("/api/events", async (CustomerEvent customerEvent, ILogger<Program> logger) =>
{
    if (sender is null)
    {
        return Results.Json(new { error = "Service Bus is not configured." }, statusCode: StatusCodes.Status503ServiceUnavailable);
    }

    var message = new ServiceBusMessage(BinaryData.FromObjectAsJson(customerEvent))
    {
        ContentType = "application/json",
        MessageId = Guid.NewGuid().ToString()
    };
    await sender.SendMessageAsync(message);
    logger.LogInformation("Published customer event {MessageId} for {CustomerId}", message.MessageId, customerEvent.CustomerId);
    return Results.Accepted(value: new { messageId = message.MessageId, traceId = Activity.Current?.TraceId.ToString() });
});

app.Run();

static async Task EnsureSchemaAsync(NpgsqlDataSource dataSource, CancellationToken cancellationToken)
{
    for (var attempt = 1; attempt <= 30; attempt++)
    {
        try
        {
            await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
            await using var command = new NpgsqlCommand(
                """
                CREATE TABLE IF NOT EXISTS notes (
                    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
                    body text NOT NULL,
                    created_at timestamptz NOT NULL DEFAULT now()
                );
                """,
                connection);
            await command.ExecuteNonQueryAsync(cancellationToken);
            return;
        }
        catch (Exception) when (attempt < 30 && !cancellationToken.IsCancellationRequested)
        {
            await Task.Delay(TimeSpan.FromSeconds(2), cancellationToken);
        }
    }
}

record NoteRequest(string? Text);
record NoteRow(int Id, string Body, string CreatedAt);
