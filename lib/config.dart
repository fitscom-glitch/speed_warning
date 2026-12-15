/// Được CI đặt bằng --dart-define=HAS_MAPS_KEY=true khi repo có secret MAPS_API_KEY.
const bool kHasMapsKey = bool.fromEnvironment('HAS_MAPS_KEY');
