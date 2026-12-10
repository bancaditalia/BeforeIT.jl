using JLD2, Dates

dir = joinpath(splitpath(dirname(pathof(@__MODULE__)))[1:(end - 1)])

nation = "italy"

# Load calibration data (with figaro input-output tables)
calibration_data = load(joinpath(dir, "data/" * nation * "/calibration/calibration/2010Q1.jld2"))["calibration_data"]
figaro = load(joinpath(dir, "data/" * nation * "/calibration/figaro/2010.jld2"))["figaro"]

# Load time series data
data = load(joinpath(dir, "data/" * nation * "/calibration/data/1996.jld2"))["data"]
ea = load(joinpath(dir, "data/" * nation * "/calibration/ea/1996.jld2"))["ea"]

# add calibration times to the data
max_calibration_date = DateTime(2016, 12, 31)
estimation_date = DateTime(1996, 12, 31)

struct CalibrationData
    calibration::Dict{String, Any}
    figaro::Dict{String, Any}
    data::Dict{String, Any}
    ea::Dict{String, Any}
    max_calibration_date::DateTime
    estimation_date::DateTime
end

const ITALY_CALIBRATION = CalibrationData(calibration_data, figaro, data, ea, max_calibration_date, estimation_date)

using Downloads

const ZENODO_REPOSITORY_URL = "https://zenodo.org/records/18698434/files/"
const AVAILABLE_COUNTRIES = ["AT", "BE", "BG", "CY", "CZ", "DE", "DK", "EE", "EL", "ES", "FI", "FR", "HR", "HU", "IE", "IT", "LT", "LU", "LV", "MT", "NL", "PL", "PT", "RO", "SE", "SI", "SK"]

"""
    download_zenodo_calibration_object(country)

`country` should be a 2-digit country code. See AVAILABLE_COUNTRIES for which countries are available.

Downloaded files are cached in a local directory (override with the
`BEFOREIT_ZENODO_CACHE` environment variable), so each country file is
downloaded from Zenodo at most once. If a cached copy exists, it is
loaded directly without network access.
"""
function zenodo_cache_dir()
    return get(
        ENV, "BEFOREIT_ZENODO_CACHE",
        joinpath(tempdir(), "BeforeIT_zenodo_cache"),
    )
end

function download_zenodo_calibration_object(country)
    if !(country in AVAILABLE_COUNTRIES)
        error("Country $(country) is not in the list of available countries. See AVAILABLE_COUNTRIES.")
    end

    cache_dir = zenodo_cache_dir()
    cache_path = joinpath(cache_dir, country * "_calibration_object.jld2")

    if !isfile(cache_path)
        mkpath(cache_dir)
        url = ZENODO_REPOSITORY_URL * country * "_calibration_object.jld2"
        # download to a temporary file and rename only on success, so that
        # a partial download caused by a timeout never ends up in the cache
        tmp_path = tempname(cache_dir) * ".jld2"
        Downloads.download(url, tmp_path)
        mv(tmp_path, cache_path; force = true)
    end

    co = load(cache_path)["calibration_object"]
    return co
end
