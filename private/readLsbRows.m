function rows = readLsbRows(path)
    image = imread(path);
    validateattributes(image, {'uint8'}, {'nonempty'});
    rows = reshape(bitget(permute(image, [3 2 1]), 1), [], size(image, 1)).';
end
