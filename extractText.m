function text = extractText(inputPath)
    rows = readLsbRows(inputPath);
    [emptyFrame, marker] = textFrame('');
    overhead = numel(emptyFrame);
    syncLength = numel(marker);
    headerLength = syncLength + 8;

    % Intact images start at bit one, even if the frame spans rows.
    if numel(rows) >= overhead + 7
        stream = reshape(rows.', 1, []);
        header = char(double(stream(1:headerLength))+'0');
        if strncmp(header, marker, syncLength)
            count = bin2dec(header(syncLength+1:end));
            period = overhead + 7*count;
            if count > 0 && period <= numel(stream)
                frame = char(double(stream(1:period))+'0');
                [text, valid] = decode(frame, syncLength);
                if valid && repeatsFrame(stream, period)
                    return
                end
            end
        end
        clear stream
    end

    lengths = false(1, 255);
    width = size(rows, 2);
    periods = overhead + 7*(1:255);
    wrapCounts = find(periods <= width & width < periods+headerLength-1);
    for row = 1:size(rows, 1)
        bits = char(double(rows(row, :))+'0');
        starts = strfind(bits, marker);
        for start = starts(starts+headerLength-1 <= width)
            count = bin2dec(bits(start+syncLength:start+headerLength-1));
            if count > 0
                lengths(count) = true;
            end
        end
        for count = wrapCounts(~lengths(wrapCounts))
            circular = [bits(1:periods(count)) bits(1:headerLength-1)];
            lengths(count) = contains(circular, [marker dec2bin(count, 8)]);
        end
    end

    text = '';
    for count = find(lengths & periods <= numel(rows))
        frame = voteFrame(rows, periods(count), [marker dec2bin(count, 8)], true);
        [candidate, valid] = decode(frame, syncLength);
        if valid
            if ~isempty(text) && ~strcmp(text, candidate)
                error('RepetitiveInk:NoWatermark', 'Multiple text frames passed validation.');
            end
            text = candidate;
        end
    end
    if isempty(text)
        error('RepetitiveInk:NoWatermark', 'No complete text frame passed validation.');
    end
end

function matches = repeatsFrame(stream, period)
    % Compare in bounded blocks against the same stream one frame earlier.
    matches = false;
    blockSize = 65536;
    for start = period+1:blockSize:numel(stream)
        last = min(start+blockSize-1, numel(stream));
        if any(stream(start:last) ~= stream(start-period:last-period))
            return
        end
    end
    matches = true;
end

function [text, valid] = decode(frame, syncLength)
    text = '';
    valid = false;
    if ~any(frame == '?')
        text = wm2Char(frame(syncLength+9:end-8));
        valid = strcmp(frame, textFrame(text));
    end
end
