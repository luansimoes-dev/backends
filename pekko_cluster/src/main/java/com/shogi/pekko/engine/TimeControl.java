package com.shogi.pekko.engine;

public record TimeControl(String id, int initialSeconds, int incrementSeconds) {
    public static TimeControl fetch(String id) {
        return switch (id == null ? "" : id) {
            case "3_0" -> new TimeControl("3_0", 180, 0);
            case "5_0" -> new TimeControl("5_0", 300, 0);
            case "15_10" -> new TimeControl("15_10", 900, 10);
            default -> new TimeControl("10_2", 600, 2);
        };
    }

    public static TimeControl fetchExact(String id) {
        return switch (id == null ? "" : id) {
            case "3_0" -> fetch("3_0");
            case "5_0" -> fetch("5_0");
            case "10_2" -> fetch("10_2");
            case "15_10" -> fetch("15_10");
            default -> null;
        };
    }
}
