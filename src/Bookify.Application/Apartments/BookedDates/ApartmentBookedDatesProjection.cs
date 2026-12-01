using System.Data;
using Bookify.Application.Abstractions.Data;
using Bookify.Domain.Bookings;
using Bookify.Domain.Bookings.Events;
using Dapper;
using MediatR;

namespace Bookify.Application.Apartments.BookedDates;

internal sealed class ApartmentBookedDatesProjection :
    INotificationHandler<BookingReservedDomainEvent>,
    INotificationHandler<BookingRejectedDomainEvent>,
    INotificationHandler<BookingCancelledDomainEvent>
{
    private static readonly int[] ActiveBookingStatuses =
    {
        (int)BookingStatus.Reserved,
        (int)BookingStatus.Confirmed,
        (int)BookingStatus.Completed
    };

    private readonly ISqlConnectionFactory _sqlConnectionFactory;

    public ApartmentBookedDatesProjection(ISqlConnectionFactory sqlConnectionFactory)
    {
        _sqlConnectionFactory = sqlConnectionFactory;
    }

    public async Task Handle(BookingReservedDomainEvent notification, CancellationToken cancellationToken)
    {
        const string sql = """
            INSERT INTO apartment_booked_dates (apartment_id, date, booking_id)
            SELECT b.apartment_id, d::date, b.id
            FROM bookings AS b
            CROSS JOIN LATERAL generate_series(b.duration_start, b.duration_end, interval '1 day') AS d
            WHERE b.id = @BookingId AND b.status = ANY(@ActiveBookingStatuses)
            ON CONFLICT (apartment_id, date) DO UPDATE SET booking_id = EXCLUDED.booking_id
            """;

        using IDbConnection connection = _sqlConnectionFactory.CreateConnection();

        await connection.ExecuteAsync(new CommandDefinition(
            sql,
            new { notification.BookingId, ActiveBookingStatuses },
            cancellationToken: cancellationToken));
    }

    public Task Handle(BookingRejectedDomainEvent notification, CancellationToken cancellationToken)
    {
        return RemoveAsync(notification.BookingId, cancellationToken);
    }

    public Task Handle(BookingCancelledDomainEvent notification, CancellationToken cancellationToken)
    {
        return RemoveAsync(notification.BookingId, cancellationToken);
    }

    private async Task RemoveAsync(Guid bookingId, CancellationToken cancellationToken)
    {
        const string sql = "DELETE FROM apartment_booked_dates WHERE booking_id = @BookingId";

        using IDbConnection connection = _sqlConnectionFactory.CreateConnection();

        await connection.ExecuteAsync(new CommandDefinition(
            sql,
            new { BookingId = bookingId },
            cancellationToken: cancellationToken));
    }
}
