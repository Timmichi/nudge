# 2026-12-20: The check-in sheet's finishing words come from the server

Date: 2026-12-20
Decision: `GET /v1/check-in` gives each day `standing` (showed_up, quiet, missed or open), and `POST /v1/check-in/answers` gives the tapped row's day's, worked out by the code that settles days, so a promise called off on Today that day shows as missed in the sheet too. Two missed-day lines the drawings didn't word: a miss that ends the streak, "Monday counts as missed, so your 41-day streak ends. Clear today to start a new one."; with no streak yet, "Monday counts as missed." After days away the sheet keeps its eyebrow and note. Rule: `specs/008-stars-streak`, "Finishing the check-in" and "The API".
Founder's words: on the server deciding the day's standing, through the coordinator: "yes sounds good for check in". The two lines and the days-away rule are the coordinator's picks under Tim's "go with your pick for everything".
