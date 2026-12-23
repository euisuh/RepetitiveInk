function [frame, agreement] = voteFrame(rows, period, marker, offsets, scores)
    [height, width] = size(rows);
    exhaustive = nargin == 5;
    columns = 0:width-1;
    if period <= numel(marker) || period > numel(rows)
        error('RepetitiveInk:NoWatermark', 'Frame does not fit the available image data.');
    end
    if ~exhaustive
        [offsets, scores] = rowScores(rows, period);
    end
    eligible = abs(offsets) < period;
    shift = rowShift(offsets(eligible), scores(eligible), period);
    if ~isempty(shift)
        [frame, agreement] = shiftedVotes(rows, period, marker, shift);
        if agreement > 0 && (~exhaustive || ~any(frame == '?'))
            return
        end
    end

    % shortcut: the sample must contain two observations per bit to infer a
    % shift, increase coverage if narrow crops with sparse observations matter.
    if exhaustive && width < period+15
        sample = rows(1:min(height, max(32, ceil(4*period/width))), :);
        bestAgreement = 0;
        bestShift = [];
        for candidate = 0:period-1
            [sampleFrame, score] = shiftedVotes(sample, period, marker, candidate);
            if score > bestAgreement && ~any(sampleFrame == '?')
                bestAgreement = score;
                bestShift = candidate;
                if score == 1
                    break
                end
            end
        end
        if ~isempty(bestShift)
            [frame, agreement] = shiftedVotes(rows, period, marker, bestShift);
            if agreement > 0 && ~any(frame == '?')
                return
            end
        end
    end

    % Fall back to rows that identify their own phase unambiguously.
    votes = zeros(period, 2);
    for row = 1:height
        markers = strfind(char(rows(row, :)+uint8('0')), marker);
        phases = unique(mod(markers-1, period));
        if isscalar(phases)
            phase = mod(columns-phases, period) + 1;
            votes = votes + accumarray([phase.', double(rows(row, :)).'+1], 1, [period 2]);
        end
    end
    total = sum(votes(:));
    if exhaustive
        total = numel(rows);
    end
    [frame, agreement] = readVotes(votes, total);
end

function [frame, agreement] = shiftedVotes(rows, period, marker, shift)
    [height, width] = size(rows);
    votes = zeros(period, 2);
    batchSize = max(1, floor(65536/width));
    for first = 1:batchSize:height
        last = min(first+batchSize-1, height);
        batch = rows(first:last, :);
        phase = mod((0:width-1) + (first-1:last-1).' * shift, period) + 1;
        votes = votes + accumarray([phase(:), double(batch(:))+1], 1, [period 2]);
    end
    [frame, agreement] = readVotes(votes, numel(rows));
    markers = strfind([frame frame(1:numel(marker)-1)], marker);
    if isscalar(markers)
        frame = circshift(frame, 1-markers, 2);
    else
        agreement = 0;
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
