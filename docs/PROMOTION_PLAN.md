# PhysioConnect search and promotion plan

## What to expect

No one can guarantee a first position, and "anything about physiotherapy" is too
broad for a new site. The realistic goal is to rank for local, specific searches
("physiotherapist at home Gandhinagar", "knee replacement physiotherapy
Ahmedabad"). Established providers such as Portea and HomeTriangle already
appear for the Ahmedabad searches, so start with Gandhinagar / GIFT City, where
you can build reviews and local mentions first. Expect organic results to take
months. Ads are the only immediate way to appear at the top.

## Week 1

1. **Deploy** the latest pages: `scripts/deploy_web.sh`.
2. **Google Search Console** (search.google.com/search-console): add the URL
   prefix `https://physio-connect-app.web.app/`, verify with the HTML tag (put it
   in `web/index.html`), submit `sitemap.xml`, then use URL Inspection >
   Request indexing on the home page and the city and condition pages.
3. **Bing Webmaster Tools:** import the site from Search Console.
4. **Google Business Profile** (business.google.com): this is what puts you in
   the map results. Category "Physiotherapist" or the closest offered. Set it up
   as a service-area business (hide the address if patients don't visit you),
   list Ahmedabad and Gandhinagar, add the website, photos and services. Use
   your real business name with no added keywords. Google will ask you to verify.
5. **Play Store listing** (below).

## Play Store listing

Paste into Play Console > Grow > Store presence > Main store listing.

**App name** (30 characters max)

    Physio Connect: Physio at Home

**Short description** (80 characters max)

    Book physiotherapists for home visits in Ahmedabad & Gandhinagar, or online.

**Full description:** keep the current one and replace its first two paragraphs with:

    Book physiotherapy at home in Ahmedabad and Gandhinagar, or an online
    physiotherapy consultation from anywhere in India. Physio Connect helps you
    find a physiotherapist for back pain, neck pain, sciatica, frozen shoulder,
    knee replacement rehab, stroke recovery, sports injuries and elderly care.

Also:
- Set the store listing website to `https://physio-connect-app.web.app/`.
- Add a Gujarati (gu) and Hindi (hi) listing, written or checked by a native speaker.
- Check that claims in the current description (in-app messaging, reminders,
  progress tracking) match what the app does today.
- Ask patients for a review after a completed session. Don't offer rewards for
  reviews and don't write them yourself: both break Google's policies.

## Month 1

- **Custom domain.** A `.in` or `.com` of your own looks more trustworthy than
  `web.app` and keeps your ranking if you change hosts. Do it early, then follow
  "Custom domain" in `SEO.md`.
- **Reviews:** aim for steady Google and Play reviews from real patients.
- **Listings:** Justdial and Sulekha, with the same name, email and phone everywhere.
- **Links:** ask each onboarded physiotherapist to link to the site from their
  social profiles or clinic page. Approach orthopaedic clinics, housing
  societies and GIFT City employers for talks or posture camps.
- **Social:** reuse the material in `all_marketing/`. Post 3 times a week:
  exercise tips, a therapist introduction, how booking works. Link to the matching
  condition page.

## Ongoing

- One useful article or condition page every two weeks, written or reviewed by a
  named physiotherapist. Health content is held to a higher standard by Google,
  so show the author and their qualification.
- Monthly: in Search Console, see which searches show your pages but get few
  clicks, and improve those titles. In Play Console, check installs from
  `utm_source=website`.

## Optional paid promotion

Google Ads (search campaign on local keywords, plus an App campaign) and
Instagram ads limited to Ahmedabad and Gandhinagar. Start with a small daily
budget you can afford to lose while learning, and stop keywords that bring no
bookings. Healthcare ads are reviewed against extra policies, so avoid promises
of cures or recovery times.
