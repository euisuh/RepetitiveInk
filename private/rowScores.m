function [offsets, scores] = rowScores(rows, maxPeriod)
    [height, width] = size(rows);
    offsets = [];
    scores = [];
    if height < 2
        return
    end

    % Score each offset once, using at most 16 pairs and 256 columns.
    pairs = unique(round(linspace(1, height-1, min(16, height-1))));
    maxOffset = min(maxPeriod-1, width-16);
    offsets = -maxOffset:maxOffset;
    scores = zeros(size(offsets));
    for k = 1:numel(offsets)
        offset = offsets(k);
        first = max(1, 1-offset);
        last = min(width, width-offset);
        columns = floor(linspace(first, last, min(256, last-first+1)));
        matches = rows(pairs, columns+offset) == rows(pairs+1, columns);
        scores(k) = mean(matches(:));
    end
end
