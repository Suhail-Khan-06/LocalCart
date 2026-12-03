/** Haversine great-circle distance as a SQL expression (km). Args are SQL fragments. */
export const sqlDistanceKm = (lat1: string, lng1: string, lat2: string, lng2: string) =>
  `(6371 * 2 * asin(sqrt(power(sin(radians(${lat2} - ${lat1}) / 2), 2) +
    cos(radians(${lat1})) * cos(radians(${lat2})) * power(sin(radians(${lng2} - ${lng1}) / 2), 2))))`;
