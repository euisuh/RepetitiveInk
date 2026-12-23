function text = wm2Char(bits)
    if mod(numel(bits), 7) ~= 0
        error('RepetitiveInk:InvalidPayloadLength', 'ASCII payloads require seven bits per character.');
    end
    groups = reshape(bits, 7, []).';
    known = all(groups ~= '?', 2);
    text = repmat('?', 1, size(groups, 1));
    if any(known)
        text(known) = char(bin2dec(groups(known, :))).';
    end
end
