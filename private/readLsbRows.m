function rows = readLsbRows(path)
    image = readCover(path);
    rows = reshape(bitget(permute(image, [3 2 1]), 1), [], size(image, 1)).';
end
