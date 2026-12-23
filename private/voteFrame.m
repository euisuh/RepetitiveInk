function [frame, agreement, budget] = voteFrame(rows, period, marker, offsets, scores, budget, validFrame)
    [height, width] = size(rows);
    exhaustive = nargin == 7;
    if period <= numel(marker) || period > numel(rows)
        error('RepetitiveInk:NoWatermark', 'Frame does not fit the available image data.');
    end
    if ~exhaustive
        budget = inf;
        [offsets, scores] = rowScores(rows, period);
    end
    eligible = abs(offsets) < period;
    shifts = rowShift(offsets(eligible), scores(eligible), period);
    if exhaustive && width >= period && ~ismember(mod(width, period), shifts)
        shifts(end+1) = mod(width, period);
    end
    frame = repmat('?', 1, period);
    agreement = 0;
    if exhaustive && width < numel(marker)
        shifts = [];
    end
    for shift = shifts
        [candidate, score, budget] = shiftedVotes(rows, period, marker, shift, budget);
        if ~exhaustive && score >= 0.85
            frame = candidate;
            agreement = score;
            return
        end
        if score >= 0.85 && score > agreement && validFrame(candidate)
            frame = candidate;
            agreement = score;
            if agreement == 1
                return
            end
        end
    end

    if exhaustive && width < period+15
        sampleHeight = max(32, ceil(4*period/width));
        if width < numel(marker)
            sampleHeight = min(sampleHeight, floor(4096/width));
        end
        sample = rows(1:min(height, sampleHeight), :);
        sampleScore = 0;
        bestShift = [];
        for shift = 0:period-1
            if budget < numel(sample)
                break
            end
            [candidate, score, budget] = shiftedVotes(sample, period, marker, shift, budget);
            if score >= 0.85 && score > sampleScore && validFrame(candidate)
                sampleScore = score;
                bestShift = shift;
                if score == 1
                    break
                end
            end
        end
        if ~isempty(bestShift)
            [candidate, score, budget] = shiftedVotes(rows, period, marker, bestShift, budget);
            if score >= 0.85 && score > agreement && validFrame(candidate)
                frame = candidate;
                agreement = score;
                if score == 1
                    return
                end
            end
        end
    end

    % Fall back to rows that identify their own phase unambiguously.
    if width < numel(marker) || (exhaustive && budget < numel(rows))
        return
    end
    budget = budget-numel(rows);
    votes = zeros(period, 2);
    for row = 1:height
        markers = strfind(char(rows(row, :)+uint8('0')), marker);
        phases = unique(mod(markers-1, period));
        if isscalar(phases)
            votes = accumulate(votes, rows(row, :), period, 0, -phases);
        end
    end
    [candidate, score] = readVotes(votes, numel(rows));
    if ~exhaustive || (score >= 0.85 && score > agreement && validFrame(candidate))
        frame = candidate;
        agreement = score;
    end
end

function [frame, agreement, budget] = shiftedVotes(rows, period, marker, shift, budget)
    if budget < numel(rows)
        frame = repmat('?', 1, period);
        agreement = 0;
        return
    end
    budget = budget-numel(rows);
    votes = accumulate(zeros(period, 2), rows, period, shift, 0);
    [frame, agreement] = readVotes(votes, numel(rows));
    markers = strfind([frame frame(1:numel(marker)-1)], marker);
    if isscalar(markers)
        frame = circshift(frame, 1-markers, 2);
    else
        agreement = 0;
    end
end

function votes = accumulate(votes, rows, period, shift, origin)
    [height, width] = size(rows);
    for left = 1:65536:width
        right = min(left+65535, width);
        columns = (left-1:right-1) + origin;
        batchSize = floor(65536/numel(columns));
        for first = 1:batchSize:height
            last = min(first+batchSize-1, height);
            batch = rows(first:last, left:right);
            phase = mod(columns + (first-1:last-1).' * shift, period) + 1;
            votes = votes + accumarray([phase(:), double(batch(:))+1], 1, [period 2]);
        end
    end
end

function shift = rowShift(offsets, scores, period)
    shift = [];
    best = max(scores);
    if ~isempty(best) && best >= 0.85
        phases = unique(mod(offsets(scores >= best-0.01), period));
        if isscalar(phases)
            shift = phases;
        end
    end
end

function [frame, agreement] = readVotes(votes, total)
    counts = sum(votes, 2);
    agreement = sum(max(votes, [], 2)) / max(1, total);
    frame = repmat('?', 1, size(votes, 1));
    frame(counts >= 2 & votes(:, 1) > votes(:, 2)) = '0';
    frame(counts >= 2 & votes(:, 2) > votes(:, 1)) = '1';
end
