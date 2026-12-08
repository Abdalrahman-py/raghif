# Raghif

Buyers book one bread bag a day at a bakery and pay for it through Jawwal Pay.

## Paying for a bag

**Hold**:
A bag set aside for one buyer while their Jawwal Pay payment is in progress. Not yet a booking.
_Avoid_: Reservation, pending purchase

**Booking**:
A paid bag for one buyer on one day, with a receipt and a place in the bakery's queue. Exists only after the payment is paid.
_Avoid_: Purchase, order, reservation

**Released hold**:
A hold whose bag went back on sale because Elias reported the payment can never be paid, or because the buyer used up all their code attempts.
_Avoid_: Cancelled hold

**Abandoned hold**:
A hold we stopped counting because the buyer's code ran out a while ago and Elias never reported a final result. A late payment on it the same day still becomes a booking.
_Avoid_: Expired hold, stale hold

**Bakery wallet**:
The Jawwal Pay wallet, linked by Elias and checked by an admin, that receives the money for one bakery's bags.
_Avoid_: Merchant wallet, provider account

**Needs refund**:
A payment that was paid but could not become a booking (wrong amount, wrong wallet, already booked that day, account deleted, or the day already over). Support settles it by hand.
_Avoid_: Failed payment
