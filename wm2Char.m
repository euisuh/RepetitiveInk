function text = wm2Char(bits)
    groups = reshape(bits, 7, []).';
    known = all(groups ~= '?', 2);
    text = repmat('?', 1, size(groups, 1));
    if any(known)
        text(known) = char(bin2dec(groups(known, :))).';
    end
end
