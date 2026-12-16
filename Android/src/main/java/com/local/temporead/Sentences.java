package com.local.temporead;

final class Sentences {
    private Sentences() {}

    static boolean ends(String word) {
        int end = word.length();
        while (end > 0 && "'\"’”»)]}」』".indexOf(word.charAt(end - 1)) >= 0) end--;
        return end > 0 && ".!?…。！？".indexOf(word.charAt(end - 1)) >= 0;
    }

    static int target(String[] words, int position, boolean forward) {
        if (words.length == 0) return position;
        if (position == words.length && forward) return position;
        int at = Math.min(position, words.length - 1);
        if (forward) {
            while (at < words.length - 1 && !ends(words[at])) at++;
            return at + 1 < words.length ? at + 1 : position;
        }
        if (at == position && at > 0 && ends(words[at - 1])) at--;
        while (at > 0 && !ends(words[at - 1])) at--;
        return at;
    }
}
