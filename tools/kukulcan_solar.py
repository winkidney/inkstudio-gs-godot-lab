"""Geometric, unrefracted El Castillo solar path from NOAA GML / Meeus."""
from datetime import datetime, timedelta, timezone
from math import asin, atan2, cos, degrees, radians, sin, tan


def position(utc, latitude, longitude, north_axis):
    t = (utc.timestamp()/86400 + 2440587.5 - 2451545) / 36525
    mean_longitude = (280.46646 + t*(36000.76983 + .0003032*t)) % 360
    anomaly = radians(357.52911 + t*(35999.05029 - .0001537*t))
    eccentricity = .016708634 - t*(.000042037 + .0000001267*t)
    correction = ((1.914602 - t*(.004817 + .000014*t))*sin(anomaly)
                  + (.019993 - .000101*t)*sin(2*anomaly) + .000289*sin(3*anomaly))
    omega = radians(125.04 - 1934.136*t)
    obliquity = radians(23+(26+(21.448-t*(46.815+t*(.00059-t*.001813)))/60)/60+.00256*cos(omega))
    apparent = radians(mean_longitude + correction - .00569 - .00478*sin(omega))
    declination = asin(sin(obliquity)*sin(apparent))
    y = tan(obliquity*.5)**2
    l = radians(mean_longitude)
    eq = 4*degrees(y*sin(2*l) - 2*eccentricity*sin(anomaly)
                   + 4*eccentricity*y*sin(anomaly)*cos(2*l)
                   - .5*y*y*sin(4*l) - 1.25*eccentricity*eccentricity*sin(2*anomaly))
    mins = (utc.hour*60 + utc.minute + (utc.second+utc.microsecond/1e6)/60 + eq + 4*longitude) % 1440
    hour = radians(mins/4 - 180)
    lat = radians(latitude)
    east = -cos(declination)*sin(hour)
    north = sin(declination)*cos(lat) - cos(declination)*cos(hour)*sin(lat)
    up = sin(declination)*sin(lat) + cos(declination)*cos(hour)*cos(lat)
    return (north_axis - degrees(atan2(east,north))) % 360, degrees(asin(up))


def director_path(survey):
    reg = survey['regression_sun']
    edit = survey['director_clock']

    def local_time(clock):
        offset = reg['time_zone'].removeprefix('UTC')
        return datetime.fromisoformat(f"{reg['local_date']}T{clock}:00{offset}")

    start, end = (local_time(edit[k]) for k in ('start','end'))
    samples = int((end-start).total_seconds()/60) + 1
    args = (reg['latitude_deg'], reg['longitude_deg'], survey['north_axis_true_deg'])
    angles = [position((start+timedelta(minutes=i)).astimezone(timezone.utc), *args)
              for i in range(samples)]
    hero = int((local_time(reg['start']['local'])-start).total_seconds()/60)
    target = ((args[2]-reg['start']['true_azimuth_deg']) % 360, reg['start']['altitude_deg'])
    if max(abs(x-y) for x,y in zip(angles[hero],target)) > 1e-8:
        raise ValueError('The computed solar path no longer agrees with the approved 16:58 proof')
    if not all(a[1] > b[1] for a,b in zip(angles,angles[1:])) or angles[-1][1] >= 0:
        raise ValueError('The s17 director path must cover geometric sunset')
    return {'local_start':start.isoformat(), 'step_minutes':1,
            'full_sun_altitude_deg':edit['full_sun_altitude_deg'],
            'hero_minute':hero, 'angles':[[round(a,10),round(h,10)] for a,h in angles]}
