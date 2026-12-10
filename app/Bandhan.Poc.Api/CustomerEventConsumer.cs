using Azure.Messaging.ServiceBus;

namespace Bandhan.Poc.Api;

public record CustomerEvent(string? CustomerId, bool SimulateFailure);

public sealed class CustomerEventConsumer(ServiceBusProcessor processor, ILogger<CustomerEventConsumer> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        processor.ProcessMessageAsync += HandleMessageAsync;
        processor.ProcessErrorAsync += HandleErrorAsync;
        await processor.StartProcessingAsync(stoppingToken);

        try
        {
            await Task.Delay(Timeout.Infinite, stoppingToken);
        }
        catch (OperationCanceledException)
        {
        }

        await processor.StopProcessingAsync(CancellationToken.None);
    }

    private Task HandleMessageAsync(ProcessMessageEventArgs args)
    {
        var customerEvent = args.Message.Body.ToObjectFromJson<CustomerEvent>();
        logger.LogInformation(
            "Processing customer event {MessageId} for {CustomerId}, delivery {DeliveryCount}",
            args.Message.MessageId, customerEvent?.CustomerId, args.Message.DeliveryCount);

        // Throwing abandons the message; after the queue's max delivery count it moves to the dead-letter queue.
        if (customerEvent?.SimulateFailure == true)
        {
            throw new InvalidOperationException($"Simulated processing failure for message {args.Message.MessageId}.");
        }

        return Task.CompletedTask;
    }

    private Task HandleErrorAsync(ProcessErrorEventArgs args)
    {
        logger.LogError(args.Exception, "Service Bus processing failed in {ErrorSource}", args.ErrorSource);
        return Task.CompletedTask;
    }
}
