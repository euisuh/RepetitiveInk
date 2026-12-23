function [frame, agreement] = voteFrame(rows, period, marker, wrapRows)
    [height, width] = size(rows);
    columns = 0:width-1;
    votes = zeros(period, 2);
    shift = rowShift(rows, period);
    if ~isempty(shift)
        phase = mod(columns + (0:height-1).' * shift, period) + 1;
        votes = accumarray([phase(:), double(rows(:))+1], 1, [period 2]);
        frame = readVotes(votes);
        markers = strfind([frame frame(1:numel(marker)-1)], marker);
        if isscalar(markers)
            votes = circshift(votes, 1-markers, 1);
            [frame, agreement] = readVotes(votes);
            return
        end
    end

    % Fall back to rows that identify their own phase unambiguously.
    votes(:) = 0;
    for row = 1:height
        bits = char(double(rows(row, :))+'0');
        markers = strfind(bits, marker);
        if isempty(markers) && nargin == 4 && wrapRows && ...
                width >= period && width < period+numel(marker)-1
            circular = [bits(1:period) bits(1:numel(marker)-1)];
            markers = strfind(circular, marker);
        end
        phases = unique(mod(markers-1, period));
        if isscalar(phases)
            phase = mod(columns-phases, period) + 1;
            votes = votes + accumarray([phase.', double(rows(row, :)).'+1], 1, [period 2]);
        end
    end
    [frame, agreement] = readVotes(votes);
end

function shift = rowShift(rows, period)
    shift = [];
    [height, width] = size(rows);
    if height < 2
        return
    end

    % Sample adjacent rows and require enough overlap to distinguish phases.
    pairs = unique(round(linspace(1, height-1, min(16, height-1))));
    maxOffset = min(period-1, width-16);
    offsets = -maxOffset:maxOffset;
    scores = zeros(size(offsets));
    for k = 1:numel(offsets)
        offset = offsets(k);
        columns = max(1, 1-offset):min(width, width-offset);
        matches = rows(pairs, columns+offset) == rows(pairs+1, columns);
        scores(k) = mean(matches(:));
    end
    best = max(scores);
    if ~isempty(best) && best >= 0.85
        phases = unique(mod(offsets(scores >= best-0.01), period));
        if isscalar(phases)
            shift = phases;
        end
    end
end

function [frame, agreement] = readVotes(votes)
    counts = sum(votes, 2);
    agreement = sum(max(votes, [], 2)) / max(1, sum(counts));
    frame = repmat('?', 1, size(votes, 1));
    frame(counts >= 2 & votes(:, 1) > votes(:, 2)) = '0';
    frame(counts >= 2 & votes(:, 2) > votes(:, 1)) = '1';
end
