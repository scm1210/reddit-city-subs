import polars as pl

BASE = "/scratch/gpfs/ENOOK/sm9518/reddit/outputs"
M = "Metropolitan Statistical Area"
D = "Metropolitan Division"

# reddit metro -> BRFSS names, in priority order
METROS = {
    "atlanta": ["Atlanta-Sandy Springs-Roswell, GA " + M],
    "austin": ["Austin-Round Rock, TX " + M],
    "baltimore": ["Baltimore-Columbia-Towson, MD " + M],
    "boston": ["Boston, MA " + D, "Boston-Quincy, MA " + D],
    "charlotte": ["Charlotte-Concord-Gastonia, NC-SC " + M],
    "chicago": ["Chicago-Naperville-Elgin, IL-IN-WI " + M],
    "columbus": ["Columbus, OH " + M],
    "dallas": ["Dallas-Plano-Irving, TX " + D],
    "denver": ["Denver-Aurora-Lakewood, CO " + M],
    "detroit": ["Detroit-Dearborn-Livonia, MI " + D],
    "houston": ["Houston-The Woodlands-Sugar Land, TX " + M],
    "kansascity": ["Kansas City, MO-KS " + M],
    "losangeles": ["Los Angeles-Long Beach-Anaheim, CA " + M, "Los Angeles-Long Beach-Anaheim, CA " + D, "Los Angeles-Long Beach-Glendale, CA " + D],
    "minneapolis_stpaul": ["Minneapolis-St. Paul-Bloomington, MN-WI " + M],
    "nashville": ["Nashville-Davidson--Murfreesboro--Franklin, TN " + M],
    "neworleans": ["New Orleans-Metairie, LA " + M],
    "nyc": ["New York-Jersey City-White Plains, NY-NJ " + D, "New York-White Plains-Wayne, NY-NJ " + D],
    "orlando": ["Orlando-Kissimmee-Sanford, FL " + M],
    "philadelphia": ["Philadelphia, PA " + D],
    "phoenix": ["Phoenix-Mesa-Scottsdale, AZ " + M],
    "portland": ["Portland-Vancouver-Hillsboro, OR-WA " + M],
    "raleigh": ["Raleigh, NC " + M],
    "saltlakecity": ["Salt Lake City, UT " + M],
    "sandiego": ["San Diego-Carlsbad, CA " + M],
    "sanfrancisco": ["San Francisco-Oakland-Fremont, CA " + M, "San Francisco-Redwood City-South San Francisco, CA " + D],
    "seattle": ["Seattle-Bellevue-Everett, WA " + D],
    "stlouis": ["St. Louis, MO-IL " + M],
    "tampa": ["Tampa-St. Petersburg-Clearwater, FL " + M],
    "vegas": ["Las Vegas-Henderson-Paradise, NV " + M],
    "washingtondc": ["Washington-Arlington-Alexandria, DC-VA-MD-WV " + M, "Washington-Arlington-Alexandria, DC-VA-MD-WV " + D],
}

# short name -> text that identifies the question
QUESTIONS = {
    "depression": "form of depression",
    "fair_poor_health": "Health Status (variable",
    "general_health": "How is your general health",
    "chd": "angina or coronary",
    "stroke": "had a stroke",
    "heart_attack": "heart attack",
    "bmi": "Body Mass Index",
    "any_drink": "at least one drink",
    "binge": "Binge drinkers",
}


def main():
    b = pl.read_csv(f"{BASE}/brfss_smart_mmsa.csv", infer_schema_length=0).filter(pl.col("break_out") == "Overall")

    rows = [(metro, name, p) for metro, names in METROS.items() for p, name in enumerate(names)]
    lk = pl.DataFrame(rows, schema=["metro", "locationdesc", "priority"], orient="row")

    parts = []
    for short, text in QUESTIONS.items():
        q = b.filter(pl.col("question").str.contains(text, literal=True)).with_columns(pl.lit(short).alias("measure"))
        print(f"{short}: responses = {q['response'].unique().sort().to_list()}")
        parts.append(q)
    q = pl.concat(parts)

    # pick one BRFSS name per metro-year-measure, using the priority order
    best = (q.join(lk, on="locationdesc")
             .select("metro", "measure", "year", "locationdesc", "priority")
             .unique()
             .sort("priority")
             .unique(["metro", "measure", "year"], keep="first"))

    out = (q.join(best, on=["measure", "year", "locationdesc"])
            .select("metro", "measure", "year", "locationdesc", "response",
                    pl.col("data_value").cast(pl.Float64).alias("pct"),
                    pl.col("confidence_limit_low").cast(pl.Float64).alias("ci_low"),
                    pl.col("confidence_limit_high").cast(pl.Float64).alias("ci_high"),
                    pl.col("sample_size").cast(pl.Int64).alias("n"))
            .sort("metro", "measure", "year", "response"))
    out.write_parquet(f"{BASE}/r_tables/brfss_metro_measures.parquet")

    # coverage: years per metro per measure within 2013-2023
    cov = (out.filter(pl.col("year").cast(pl.Int32).is_between(2013, 2023))
              .group_by("metro", "measure").agg(pl.col("year").n_unique().alias("years"))
              .pivot(on="measure", index="metro", values="years")
              .fill_null(0)
              .sort("metro"))
    with pl.Config(tbl_rows=40, tbl_cols=20):
        print(cov)


if __name__ == "__main__":
    main()
