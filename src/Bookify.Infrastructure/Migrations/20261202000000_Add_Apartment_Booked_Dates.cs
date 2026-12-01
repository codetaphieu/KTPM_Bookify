using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Bookify.Infrastructure.Migrations
{
    [DbContext(typeof(ApplicationDbContext))]
    [Migration("20261202000000_Add_Apartment_Booked_Dates")]
    public partial class AddApartmentBookedDates : Migration
    {
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql("""
                CREATE TABLE apartment_booked_dates (
                    apartment_id uuid NOT NULL REFERENCES apartments (id) ON DELETE CASCADE,
                    date date NOT NULL,
                    booking_id uuid NOT NULL,
                    CONSTRAINT pk_apartment_booked_dates PRIMARY KEY (apartment_id, date)
                );

                CREATE INDEX ix_apartment_booked_dates_booking_id ON apartment_booked_dates (booking_id);

                INSERT INTO apartment_booked_dates (apartment_id, date, booking_id)
                SELECT b.apartment_id, d::date, b.id
                FROM bookings AS b
                CROSS JOIN LATERAL generate_series(b.duration_start, b.duration_end, interval '1 day') AS d
                WHERE b.status IN (1, 2, 5)
                ON CONFLICT DO NOTHING;
                """);
        }

        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql("DROP TABLE IF EXISTS apartment_booked_dates;");
        }
    }
}
