function text = extractText(inputPath)
    rows = readLsbRows(inputPath);
    [emptyFrame, marker] = textFrame('');
    overhead = numel(emptyFrame);
    syncLength = numel(marker);
    rowBits = char(double(rows)+'0');
    lengths = false(1, 255);

    for row = 1:size(rows, 1)
        starts = strfind(rowBits(row, :), marker);
        for start = starts(starts+syncLength+7 <= size(rows, 2))
            count = bin2dec(rowBits(row, start+syncLength:start+syncLength+7));
            if count > 0
                lengths(count) = true;
            end
        end
    end

    for count = find(lengths)
        frame = voteFrame(rows, overhead+7*count, [marker dec2bin(count, 8)]);
        [text, valid] = decode(frame, syncLength);
        if valid
            return
        end
    end
    % A frame can cross row boundaries in an uncropped image. Require the
    % entire stream to agree with its phase before accepting that layout.
    stream = reshape(rowBits.', 1, []);
    for start = strfind(stream, marker)
        if start+syncLength+7 <= numel(stream)
            count = bin2dec(stream(start+syncLength:start+syncLength+7));
            last = start+overhead+7*count-1;
            if count > 0 && last <= numel(stream)
                frame = stream(start:last);
                [text, valid] = decode(frame, syncLength);
                phase = mod((1:numel(stream))-start, numel(frame)) + 1;
                if valid && all(stream == frame(phase))
                    return
                end
            end
        end
    end

    error('RepetitiveInk:NoWatermark', 'No complete text frame passed validation.');
end

function [text, valid] = decode(frame, syncLength)
    text = '';
    valid = false;
    if ~any(frame == '?')
        text = wm2Char(frame(syncLength+9:end-8));
        valid = strcmp(frame, textFrame(text));
    end
end
