function image = readCover(path)
    [image, map, alpha] = imread(path);
    if ~isempty(map)
        error('RepetitiveInk:IndexedImage', 'Convert indexed images to grayscale or RGB first.');
    end
    if ~isempty(alpha) || ~ismember(size(image, 3), [1 3])
        error('RepetitiveInk:UnsupportedChannels', 'Use grayscale or RGB images without transparency.');
    end
    validateattributes(image, {'uint8'}, {'nonempty'});
end
